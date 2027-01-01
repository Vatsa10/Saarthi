import XCTest
@testable import Saarthi

@MainActor
final class AgentLoopTests: XCTestCase {
    private var tools: FakeTools!
    private var permissions: PermissionManager!
    private var loop: AgentLoop!
    private var budget = 0
    private var fallback: String?
    private var restored: [String] = []
    private var store: ChatStore!
    private var runs: RunStore!

    override func setUp() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "loop-\(UUID())")
        store = ChatStore(url: dir.appending(path: "chat.json"))
        runs = RunStore(folder: dir.appending(path: "runs"))
    }

    private func make(_ mode: PermissionMode, _ replies: [StubProtocol.Reply]) {
        StubProtocol.reset(replies)
        tools = FakeTools()
        permissions = PermissionManager(mode: mode, defaults: freshDefaults())
        let client = AnthropicClient(protocolClasses: [StubProtocol.self], sleep: { _ in }) { .init(baseURL: URL(string: "https://api.test")!, apiKey: "k") }
        loop = AgentLoop(client: client, tools: tools, permissions: permissions,
                         store: store, runs: runs,
                         config: .init(model: { "m" }, fallback: { [unowned self] in fallback }, tokenBudget: { [unowned self] in budget }, javascript: { false },
                                       context: { SystemPrompt.context(device: "<ctx>", viewport: .zero, mode: .auto, tabs: "", todo: $0.todo, notes: $0.notes) },
                                       tabs: { ["https://a.test/page"] }, restoreTabs: { [unowned self] in restored = $0 }))
    }
    private func assertValid(_ line: UInt = #line) {
        XCTAssertNil(loop.chat.conversation.problem, line: line)
        XCTAssertTrue(loop.chat.conversation.pendingToolCalls.isEmpty, line: line)
    }
    private func toolStep(_ i: Int, input: JSONValue? = nil, tokens: Int = 10) -> StubProtocol.Reply {
        SSE.message([SSE.thinking, SSE.tool("t\(i)", "read_page", input ?? ["n": .int(i)])], stop: "tool_use", input: tokens)
    }
    private let end = SSE.message([SSE.text("done")], stop: "end_turn")

    func testToolRoundTripSendsThinkingBackUnchanged() async {
        make(.ask, [toolStep(1), end])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(tools.calls.count, 1)
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        XCTAssertEqual(StubProtocol.requests[1]["messages"]?.array?[1]["content"]?.array?.first, SSE.thinking)
        XCTAssertEqual(StubProtocol.requests[0]["system"], StubProtocol.requests[1]["system"])
        XCTAssertEqual(loop.state, .idle)
        assertValid()
    }

    func testUsageOfTheSmallModelIsKeptApart() async {
        make(.ask, [toolStep(1), end])
        tools.handler = { [unowned self] _ in
            var u = Usage()
            u.input = 2_000
            loop.addUsage(u, small: true)
            return "found"
        }
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(loop.run?.smallUsage?.input, 2_000)
        XCTAssertEqual(loop.taskTokens, loop.run?.charged)
        XCTAssertLessThan(loop.taskTokens, 1_000)
        XCTAssertGreaterThan(loop.run?.usage.total ?? 0, 2_000)
    }

    func testStopMidStreamDiscardsTheReply() async throws {
        make(.ask, [SSE.message([SSE.text("partial")], stop: nil)])
        StubProtocol.hang = true
        loop.send("go")
        try await eventually("streamed text") { self.loop.streaming == "partial" }
        loop.stop()
        await loop.finished()
        XCTAssertEqual(loop.chat.conversation.messages.count, 1)
        XCTAssertEqual(loop.state, .idle)
        assertValid()
    }

    func testStopMidTool() async throws {
        make(.ask, [toolStep(1)])
        tools.handler = { _ in try await Task.sleep(nanoseconds: 60_000_000_000); return "" }
        loop.send("go")
        try await eventually("tool start") { self.tools.calls.count == 1 }
        loop.stop()
        await loop.finished()
        XCTAssertEqual(loop.chat.conversation.toolResults.first?.text, "Stopped by the user.")
        assertValid()
        StubProtocol.reset([end])
        loop.send("carry on")
        await loop.finished()
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        assertValid()
    }

    func testStopWhileACardIsOpen() async throws {
        make(.ask, [toolStep(1)])
        tools.handler = { [unowned self] _ in _ = await permissions.allow(host: "a.com", action: "read a.com"); try Task.checkCancellation(); return "" }
        loop.send("go")
        try await eventually("card") { self.permissions.card != nil }
        loop.stop()
        await loop.finished()
        XCTAssertNil(permissions.card)
        assertValid()
    }

    func testMaxTokensDropsTheCutOffToolCall() async {
        let cut = StubProtocol.Reply(body: SSE.line(["type": "content_block_start", "index": 0, "content_block": SSE.tool("t", "navigate")])
            + SSE.line(["type": "content_block_delta", "index": 0, "delta": ["type": "input_json_delta", "partial_json": "{\"ur"]])
            + SSE.line(["type": "message_delta", "delta": ["stop_reason": "max_tokens"]]) + SSE.line(["type": "message_stop"]))
        make(.ask, [cut, end])
        loop.send("go")
        await loop.finished()
        XCTAssertTrue(tools.calls.isEmpty)
        XCTAssertEqual(loop.chat.conversation.messages[0].content.last, .text("Your reply was cut off. Continue."))
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        assertValid()
    }

    func testCheckInAfterFiftyStepsExceptInAuto() async throws {
        let steps = (0..<51).map { toolStep($0) } + [end]
        make(.ask, steps)
        loop.send("go")
        try await eventually("check-in") { self.permissions.card != nil }
        XCTAssertEqual(tools.calls.count, 50)
        permissions.answer(.deny)
        await loop.finished()
        assertValid()

        make(.auto, steps)
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(tools.calls.count, 51)
        XCTAssertEqual(permissions.cardsShown, 0)
        XCTAssertEqual(loop.chat.items.last?.text, "done")
    }

    func testLoopGuardWarnsAtThreeAndStopsAtSix() async {
        make(.auto, (0..<6).map { toolStep($0, input: ["same": 1]) } + [end])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(tools.calls.count, 6)
        let warned = loop.chat.conversation.toolResults.map { $0.text.contains("repeating yourself") }
        XCTAssertEqual(warned, [false, false, true, true, true, true])
        XCTAssertTrue(loop.lastError?.contains("6 times") == true)
        XCTAssertEqual(StubProtocol.requests.last?["tool_choice"], ["type": "none"], "it still answers from what it has")
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        XCTAssertEqual(loop.run?.status, .failed)
        assertValid()
    }

    func testARowOfScrollsInOneReplyIsOneTry() async {
        let scroll: (Int) -> JSONValue = { SSE.tool("s\($0)", "computer", ["action": "scroll", "scroll_direction": "down"]) }
        make(.auto, [SSE.message((0..<8).map(scroll), stop: "tool_use"), end])
        tools.handler = { _ in "did not move; already at the end" }
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(tools.calls.count, 1, "the rest is pointless")
        XCTAssertNil(loop.lastError)
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        assertValid()
    }

    func testLoopGuardResetsWhenTheResultChanges() async {
        make(.auto, (0..<8).map { toolStep($0, input: ["same": 1]) } + [end])
        var n = 0
        tools.handler = { _ in n += 1; return "\(n / 2)" }
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(tools.calls.count, 8)
        XCTAssertNil(loop.lastError)
    }

    func testAutoSummariseLeavesAValidConversation() async {
        let summary = StubProtocol.Reply(body: #"{"content":[{"type":"text","text":"SUMMARY"}],"usage":{"input_tokens":5,"output_tokens":5}}"#)
        make(.auto, [toolStep(1), toolStep(2, tokens: 200_000), toolStep(3, tokens: 160_000), summary, toolStep(4), end])
        loop.send("the original task")
        await loop.finished()
        XCTAssertNil(loop.lastError)
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        let ask = StubProtocol.requests[3]
        XCTAssertNil(ask["tools"])
        XCTAssertEqual(ask["stream"], false)
        let after = StubProtocol.requests[4]["messages"]?.array
        XCTAssertEqual(after?.count, 1)
        let text = after?.first?.text ?? ""
        for part in ["the original task", "SUMMARY", "<ctx>"] { XCTAssertTrue(text.contains(part), part) }
        XCTAssertEqual(StubProtocol.requests[4]["tools"], StubProtocol.requests[0]["tools"])
        XCTAssertTrue(loop.chat.items.contains { $0.kind == .note && $0.text.contains("summarised") })
        assertValid()
    }

    func testTokenBudgetPausesAndAsks() async throws {
        budget = 100
        make(.auto, [toolStep(1, tokens: 150), end])
        loop.send("go")
        try await eventually("budget card") { self.permissions.card != nil }
        XCTAssertEqual(StubProtocol.requests.count, 1)
        permissions.answer(.approve)
        await loop.finished()
        XCTAssertEqual(loop.chat.items.last?.text, "done")
    }

    func testTheAnswerAtTheTokenCapComesFromTheNotes() async throws {
        budget = 100
        make(.auto, [SSE.message([SSE.tool("t1", "note_save", ["title": "Phones", "content": "Moto G67: 210 g, fails"])], stop: "tool_use", input: 150), end])
        loop.send("go")
        try await eventually("budget card") { self.permissions.card != nil }
        permissions.answer(.deny)
        await loop.finished()
        let last = StubProtocol.requests[1]
        XCTAssertEqual(last["tool_choice"], ["type": "none"])
        XCTAssertTrue(last["messages"]!.array!.last!.text.contains("Moto G67: 210 g, fails"), last["messages"]!.array!.last!.text)
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        assertValid()
    }

    func testLargeBodiesArePackedAndSentPlainWhenRefused() async throws {
        StubProtocol.reset([.init(status: 400, body: #"{"error":{"type":"invalid_request_error","message":"bad body"}}"#), end, end])
        let client = AnthropicClient(protocolClasses: [StubProtocol.self], sleep: { _ in }) { .init(baseURL: URL(string: "https://api.test")!, apiKey: "k") }
        let big: JSONValue = ["model": "m", "text": .string(String(repeating: "abc ", count: 50_000))]
        _ = try await client.stream(big)
        XCTAssertNotNil(StubProtocol.requests[0]["gzip"])
        XCTAssertEqual(StubProtocol.requests[1], big)
        _ = try await client.stream(big)
        XCTAssertEqual(StubProtocol.requests[2], big, "it does not try again")
    }

    func testCalculatorIsExactAndRefusesAnythingElse() throws {
        XCTAssertEqual(try Calculator.run("0.1 + 0.2").value, Decimal(string: "0.3"))
        let r = try Calculator.run("1,249.50 + 99 - (2 * 3) / 4")
        XCTAssertEqual(r.value, Decimal(string: "1347")); XCTAssertEqual(r.numbers, 5)
        XCTAssertEqual(try Calculator.run("-(2+3)*2").value, -10)
        for bad in ["", "1/0", "2+", "(1", "1..2", "alert(1)", "₹5", "1 2)"] { XCTAssertThrowsError(try Calculator.run(bad), bad) }
    }

    func testGzipIsRead() throws {
        // The check value of this text, as gzip(1) writes it, and the length.
        let z = try XCTUnwrap(Data("hello".utf8).gzipped)
        XCTAssertEqual([UInt8](z.suffix(8)), [0x86, 0xa6, 0x10, 0x36, 5, 0, 0, 0])
        XCTAssertEqual(try (z.dropFirst(10).dropLast(8) as NSData).decompressed(using: .zlib) as Data, Data("hello".utf8))
    }

    func testASilentStreamIsAskedAgain() async throws {
        StubProtocol.reset([SSE.message([SSE.text("par")], stop: nil), end])
        StubProtocol.stallFirst = true
        let client = AnthropicClient(protocolClasses: [StubProtocol.self], silence: 1, sleep: { _ in }) { .init(baseURL: URL(string: "https://api.test")!, apiKey: "k") }
        let began = Date()
        let r = try await client.stream(["model": "m"])
        XCTAssertEqual(StubProtocol.requests.count, 2)
        XCTAssertEqual(r.stopReason, "end_turn")
        XCTAssertLessThan(Date().timeIntervalSince(began), 10)
    }

    func testRejectedKeyEndsTheRunAndOpensSettings() async {
        make(.ask, [.init(status: 401, body: "{}")])
        var opened = false
        loop.onKeyRejected = { opened = true }
        loop.send("go")
        await loop.finished()
        XCTAssertTrue(opened)
        XCTAssertEqual(loop.lastError, "API key rejected")
        assertValid()
    }

    func testStaleThinkingIsDroppedAndRetriedOnce() async {
        let stale = StubProtocol.Reply(status: 400, body: #"{"error":{"type":"invalid_request_error","message":"messages.1.content.0: Invalid `signature` in `thinking` block. The block is bound to a different conversation."}}"#)
        make(.ask, [toolStep(1), stale, end])
        loop.send("go")
        await loop.finished()
        XCTAssertFalse(StubProtocol.requests[2].text.contains("signature"))
        XCTAssertEqual(loop.chat.items.last?.text, "done")
    }

    func testBackgroundHoldsToolsUntilReturn() async throws {
        make(.ask, [toolStep(1), end])
        loop.setBackground(true)
        loop.send("go")
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(loop.state, .paused)
        XCTAssertTrue(tools.calls.isEmpty)
        loop.setBackground(false)
        await loop.finished()
        XCTAssertEqual(tools.calls.count, 1)
    }

    // MARK: - Task runs

    private func todo(_ i: Int, _ status: String) -> StubProtocol.Reply {
        SSE.message([SSE.tool("td\(i)", "todo_write", ["items": [["id": "1", "text": "first", "status": .string(status)]]])], stop: "tool_use")
    }
    private let saveNote = SSE.message([SSE.tool("n1", "note_save", ["title": "Price", "content": "₹1,499 exactly", "url": "https://a.test/x"])], stop: "tool_use")

    func testCompletionGuardFiresOnce() async {
        make(.auto, [todo(1, "pending"), end, end])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(StubProtocol.requests.count, 3)
        XCTAssertTrue(StubProtocol.requests[2]["messages"]!.text.contains("still open"))
        XCTAssertEqual(loop.run?.status, .done)
        assertValid()

        make(.auto, [todo(1, "done"), end])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(StubProtocol.requests.count, 2, "nothing open, no reminder")
        XCTAssertTrue(tools.calls.isEmpty, "todo_write never reaches the page tools")
    }

    func testRunIsPersistedWithTodoNotesAndAnswer() async {
        make(.auto, [todo(1, "done"), saveNote, end])
        loop.send("find the price")
        await loop.finished()
        let r = runs.all().first
        XCTAssertEqual(r?.prompt, "find the price")
        XCTAssertEqual(r?.status, .done)
        XCTAssertEqual(r?.steps, 3)
        XCTAssertEqual(r?.todo.first?.status, .done)
        XCTAssertEqual(r?.notes.first?.content, "₹1,499 exactly")
        XCTAssertEqual(r?.finalAnswer, "done")
        XCTAssertEqual(r?.tabURLs, ["https://a.test/page"])
        XCTAssertNil(runs.takeInterrupted())
        XCTAssertEqual(store.load()?.notes, r?.notes)
    }

    func testResumeAfterARestartWithAPendingToolCall() async throws {
        make(.auto, [toolStep(1)])
        tools.handler = { _ in try await Task.sleep(nanoseconds: 60_000_000_000); return "" }
        loop.send("the task")
        try await eventually("tool start") { self.tools.calls.count == 1 }
        // A second loop on the same files is what the next launch sees.
        let old = loop!
        make(.auto, [end])
        XCTAssertEqual(loop.interrupted?.prompt, "the task")
        XCTAssertEqual(loop.chat.conversation.toolResults.last?.text, "the app restarted; the page may have changed, read it again")
        loop.resume()
        await loop.finished()
        XCTAssertEqual(restored, ["https://a.test/page"])
        XCTAssertEqual(loop.run?.status, .done)
        XCTAssertEqual(loop.run?.prompt, "the task")
        XCTAssertNil(loop.interrupted)
        assertValid()
        old.stop()
        await old.finished()
    }

    func testTodoAndNotesSurviveCompactionAndSummary() async {
        let summary = StubProtocol.Reply(body: #"{"content":[{"type":"text","text":"SUMMARY"}],"usage":{"input_tokens":5,"output_tokens":5}}"#)
        make(.auto, [todo(1, "done"), saveNote] + (1...4).map { toolStep($0) } + [toolStep(5, tokens: 200_000), toolStep(6, tokens: 160_000), summary, end])
        loop.send("go")
        await loop.finished()
        let compacted = StubProtocol.requests[7]["messages"]!.text
        XCTAssertTrue(compacted.contains("removed]"))
        XCTAssertTrue(compacted.contains("[done] 1. first"))
        let rebuilt = StubProtocol.requests[9]["messages"]!.text
        for part in ["SUMMARY", "₹1,499 exactly", "[done] 1. first"] { XCTAssertTrue(rebuilt.contains(part), part) }
        XCTAssertNil(loop.lastError)
        assertValid()
    }

    func testWarnsOnceBeforeTheBudgetEnds() async {
        budget = 1000
        make(.auto, [toolStep(1, tokens: 300), toolStep(2, tokens: 600), toolStep(3, tokens: 20), end])
        loop.send("go")
        await loop.finished()
        let sent = StubProtocol.requests.map { $0["messages"]!.text.components(separatedBy: "nearly used up").count - 1 }
        XCTAssertEqual(sent, [0, 0, 1, 1])
        assertValid()
    }

    func testOverloadSwitchesToTheFallbackModel() async {
        let busy = StubProtocol.Reply(status: 529, body: #"{"error":{"type":"overloaded_error","message":"Overloaded"}}"#)
        fallback = "second"
        make(.ask, [busy, busy, toolStep(1), end])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(StubProtocol.requests.compactMap { $0["model"]?.string }, ["m", "m", "second", "second"])
        XCTAssertEqual(tools.calls.count, 1)
        XCTAssertNil(loop.lastError)
        assertValid()
    }

    func testEmptyReplyIsAskedAgain() async {
        make(.ask, [SSE.message([SSE.thinking], stop: "end_turn"), end])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(StubProtocol.requests.count, 2)
        XCTAssertEqual(StubProtocol.requests[0]["messages"], StubProtocol.requests[1]["messages"])
        XCTAssertEqual(loop.chat.items.last?.text, "done")
        make(.ask, Array(repeating: SSE.message([], stop: "end_turn"), count: 3))
        await loop.newChat()
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(StubProtocol.requests.count, 3)
        XCTAssertNotNil(loop.lastError)
        assertValid()
    }

    func testEveryFaultIsDocumented() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "TROUBLESHOOTING", withExtension: "md"))
        let doc = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(Set(Fault.all.map(\.code)).count, Fault.all.count, "codes are unique")
        for f in Fault.all {
            XCTAssertTrue(doc.contains("## \(f.label)\n"), "\(f.label) has no section")
            XCTAssertFalse(f.steps.isEmpty, f.label)
        }
        XCTAssertEqual(doc.components(separatedBy: "\n## SA-").count - 1, Fault.all.count, "a section without a fault")
    }

    func testFailureShowsItsCodeAndSteps() async {
        make(.ask, [.init(status: 400, body: #"{"error":{"type":"invalid_request_error","message":"no credit"}}"#)])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(loop.lastError, "no credit")
        XCTAssertTrue(loop.chat.items.last!.text.hasPrefix("no credit (SA-22)\n1. "), loop.chat.items.last!.text)
    }

    func testDebugServerNeedsItsToken() async throws {
        var state = "idle", started: [[String: Any]] = [], cancelled = 0
        let server = DebugServer(token: "0123456789abcdef", state: { state }, start: { started.append($0); state = "running" }, cancel: { cancelled += 1; state = "idle" })
        try server.listen(on: 18791)
        defer { server.close() }
        func ask(_ path: String, _ method: String = "GET", token: String? = "0123456789abcdef", body: String? = nil) async throws -> (Int, String) {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:18791" + path)!)
            r.httpMethod = method
            r.setValue(token, forHTTPHeaderField: "X-Saarthi-Token")
            r.httpBody = body.map { Data($0.utf8) }
            let (d, h) = try await URLSession.shared.data(for: r)
            return ((h as! HTTPURLResponse).statusCode, String(decoding: d, as: UTF8.self))
        }
        try await eventually("listening") { (try? await ask("/status"))?.0 == 200 }
        let refused = try await ask("/task", "POST", token: nil, body: #"{"e2ePrompt":"x"}"#)
        XCTAssertEqual(refused.0, 403)
        XCTAssertTrue(started.isEmpty)
        let ok = try await ask("/task", "POST", body: #"{"evalTaskId":"a1","e2ePrompt":"नमस्ते"}"#)
        XCTAssertEqual(ok.0, 200)
        XCTAssertEqual(started.first?["e2ePrompt"] as? String, "नमस्ते")
        let second = try await ask("/task", "POST", body: "{}")
        XCTAssertEqual(second.0, 409, "one task at a time")
        _ = try await ask("/cancel", "POST")
        XCTAssertEqual(cancelled, 1)
    }

    func testIslandFollowsTheLoop() async throws {
        XCTAssertNil(Island.content(.idle, status: "x", asking: false))
        XCTAssertEqual(Island.content(.running, status: "Clicking Save", asking: false), .init(phase: .working, step: "Clicking Save"))
        XCTAssertEqual(Island.content(.running, status: "Clicking Save", asking: true)?.phase, .waiting)
        XCTAssertEqual(Island.content(.paused, status: "", asking: false)?.phase, .paused)
        // Stop in the island reaches the loop.
        make(.ask, [toolStep(1), end])
        var told = 0
        loop.onStatus = { told += 1 }
        tools.handler = { _ in try await Task.sleep(nanoseconds: 5_000_000_000); return "late" }
        let seen = NotificationCenter.default.addObserver(forName: .stopTask, object: nil, queue: .main) { [loop] _ in MainActor.assumeIsolated { loop!.stop() } }
        defer { NotificationCenter.default.removeObserver(seen) }
        loop.send("go")
        try await eventually("tool") { self.tools.calls.count == 1 }
        _ = try await StopTaskIntent().perform()
        await loop.finished()
        XCTAssertEqual(loop.run?.status, .stopped)
        XCTAssertGreaterThan(told, 0)
        assertValid()
    }

    func testStartIntentTellsTheScreen() async throws {
        StartTaskIntent.pending = false
        let told = expectation(forNotification: .startTask, object: nil)
        _ = try await StartTaskIntent().perform()
        await fulfillment(of: [told], timeout: 2)
        XCTAssertEqual(SaarthiShortcuts.appShortcuts.count, 1)
    }

    func testLostConnectionCanBeResumedWithTodoAndNotes() async throws {
        let down = StubProtocol.Reply(status: 500, body: #"{"error":{"type":"api_error","message":"down"}}"#)
        let work = SSE.message([SSE.tool("w", "todo_write", ["items": [["id": "1", "text": "First", "status": "done"], ["id": "2", "text": "Second", "status": "pending"]]]),
                                SSE.tool("n", "note_save", ["title": "Price", "content": "12"])], stop: "tool_use")
        make(.ask, [work] + Array(repeating: down, count: 5) + [end, end])
        loop.send("go")
        await loop.finished()
        let id = try XCTUnwrap(loop.interrupted?.id)
        XCTAssertEqual(loop.run?.status, .failed)
        loop.resume()
        await loop.finished()
        XCTAssertEqual(loop.run?.id, id, "the same run goes on")
        XCTAssertEqual(restored, [], "the tabs never closed")
        let last = try XCTUnwrap(StubProtocol.requests[6]["messages"]?.array?.last).text
        for part in ["Second", "Price", "Leave finished items alone"] { XCTAssertTrue(last.contains(part), last) }
        XCTAssertNil(loop.interrupted)
        assertValid()
    }

    func testStuckTriesOneOtherRouteThenAsks() {
        var g = LoopGuard()
        func press(_ i: Int, _ result: String) -> LoopGuard.Verdict {
            g.record(ToolCall(id: "\(i)", name: "computer", input: ["action": "left_click", "ref": .string("ref_\(i)")]), ToolResult(id: "\(i)", content: [.text(result)], stub: ""))
        }
        XCTAssertEqual((1...8).map { press($0, "clicked; nothing visible changed") }, [.ok, .ok, .ok, .fallback, .ok, .ok, .ok, .stuck])
        XCTAssertEqual(press(9, "clicked; URL changed"), .ok)
        // Two pages, back and forth.
        g = LoopGuard()
        let circle = (1...12).map { press($0 % 2, $0 % 2 == 0 ? "clicked A; page content changed" : "clicked B; page content changed") }
        XCTAssertEqual(circle.first { $0 != .ok }, .fallback)
        XCTAssertTrue(circle.contains(.stuck))
        XCTAssertNotNil(LoopGuard.reminder(.stuck))
        XCTAssertNil(LoopGuard.reminder(.ok))
    }

    func testMetricsCountCallsAndActions() async throws {
        make(.ask, [toolStep(1), SSE.message([SSE.tool("a", "navigate", ["url": "https://a.test"]), SSE.tool("b", "computer", ["action": "screenshot"])], stop: "tool_use"), end])
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(loop.metrics.modelCalls, 3)
        XCTAssertEqual(loop.metrics.actions, 1, "reading and looking are not actions")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(loop.metrics.firstAction), 0)
    }

    func testIncompleteAnswerIsSentBackOnce() async {
        let model = FakeDecisions()
        model.answers["complete"] = Decision(choice: "no", agreed: true)
        make(.ask, [toolStep(1), SSE.message([SSE.text("half")], stop: "end_turn"), SSE.message([SSE.text("whole")], stop: "end_turn")])
        loop.decisions = model
        loop.send("Do A and B")
        await loop.finished()
        XCTAssertEqual(loop.run?.finalAnswer, "whole")
        XCTAssertEqual(model.asked.count, 1)
        XCTAssertTrue(model.asked[0].1.contains("Do A and B") && model.asked[0].1.contains("half"))
        assertValid()
        // No answer from the check: the run ends as before.
        model.answers["complete"] = .some(nil)
        make(.ask, [toolStep(1), end])
        loop.decisions = model
        loop.send("go")
        await loop.finished()
        XCTAssertEqual(StubProtocol.requests.count, 2)
    }

    func testWhatDoesNotCountAsStuck() {
        var g = LoopGuard()
        func press(_ i: Int, _ result: String, error: Bool = false, reply: Int? = nil, name: String = "computer") -> LoopGuard.Verdict {
            g.record(ToolCall(id: "\(i)", name: name, input: ["action": "left_click", "ref": .string("ref_\(i)")]), ToolResult(id: "\(i)", isError: error, content: [.text(result)], stub: ""), reply: reply)
        }
        XCTAssertEqual(Set((1...12).map { press($0, "not run: the page changed, read it again", error: true) }), [.ok])
        XCTAssertEqual(Set((1...12).map { press($0, "textbox \"A\" is now \"b\"; nothing else changed", name: "form_input") }), [.ok], "a filled field is progress")
        XCTAssertEqual(Set((1...12).map { press($0, "clicked; nothing visible changed", reply: 1) }), [.ok], "one reply is one attempt")
        XCTAssertEqual((2...8).map { press($0 + 20, "clicked; nothing visible changed", reply: $0) }, [.ok, .ok, .fallback, .ok, .ok, .ok, .stuck])
    }
}
