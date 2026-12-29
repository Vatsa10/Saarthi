import XCTest
@testable import Saarthi

final class SSEParserTests: XCTestCase {
    private let stream = """
    event: message_start
    data: {"type":"message_start","message":{"usage":{"input_tokens":412,"cache_read_input_tokens":5120,"output_tokens":1}}}

    event: ping
    data: {"type":"ping"}

    data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}
    data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"abc"}}
    data: {"type":"content_block_stop","index":0}
    data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}
    data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"नमस्ते 👋"}}
    data: {"type":"content_block_delta","index":1,"delta":{"type":"future_delta","x":1}}
    data: {"type":"content_block_stop","index":1}
    data: {"type":"content_block_start","index":2,"content_block":{"type":"tool_use","id":"t1","name":"read_page","input":{}}}
    data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"{\\"filter\\": \\"inter"}}
    data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"active\\"}"}}
    data: {"type":"content_block_stop","index":2}
    data: {"type":"content_block_start","index":3,"content_block":{"type":"tool_use","id":"t2","name":"tabs_context","input":{}}}
    data: {"type":"content_block_delta","index":3,"delta":{"type":"input_json_delta","partial_json":""}}
    data: {"type":"content_block_stop","index":3}
    data: {"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":58}}
    data: {"type":"message_stop"}

    """

    func testEveryChunkSizeGivesTheSameMessage() throws {
        let bytes = Data(stream.utf8)
        for size in [1, 2, 3, 7, 50, 1000, bytes.count] {
            var p = SSEParser(), acc = ResponseAccumulator()
            var i = 0
            while i < bytes.count {
                try p.feed(bytes.subdata(in: i..<min(i + size, bytes.count))).forEach { try acc.apply($0) }
                i += size
            }
            let r = acc.response
            XCTAssertEqual(r.content, [
                .raw(["type": "thinking", "thinking": "", "signature": "abc"]),
                .text("नमस्ते 👋"),
                .toolUse(ToolCall(id: "t1", name: "read_page", input: ["filter": "interactive"])),
                .toolUse(ToolCall(id: "t2", name: "tabs_context", input: [:]))
            ], "chunk size \(size)")
            XCTAssertEqual(r.stopReason, "tool_use")
            XCTAssertEqual(r.usage.prompt, 5532)
            XCTAssertEqual(r.usage.output, 58)
            XCTAssertTrue(acc.finished)
        }
    }

    /// Streams recorded from the real API with devtools/record_streams.py.
    func testRecordedStreams() throws {
        let folder = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "fixtures", withExtension: nil)).appending(path: "streams")
        for (name, tools, stop, thinks) in [("parallel-tools", 3, "tool_use", true), ("answer", 0, "end_turn", false), ("cut-off", 0, "max_tokens", false), ("forced-choice", 1, "tool_use", false)] {
            let bytes = try Data(contentsOf: folder.appending(path: name + ".sse"))
            var first: APIResponse?
            for size in [1, 7, 1000, bytes.count] {
                var p = SSEParser(), acc = ResponseAccumulator(), i = 0
                while i < bytes.count {
                    try p.feed(bytes.subdata(in: i..<min(i + size, bytes.count))).forEach { try acc.apply($0) }
                    i += size
                }
                XCTAssertTrue(acc.finished, name)
                if let first { XCTAssertEqual(acc.response.content, first.content, "\(name), chunk size \(size)") } else { first = acc.response }
            }
            let r = try XCTUnwrap(first)
            let calls = r.content.compactMap { if case .toolUse(let c) = $0 { return c } else { return nil } }
            XCTAssertEqual(r.stopReason, stop, name)
            XCTAssertGreaterThanOrEqual(calls.count, tools, name)
            XCTAssertTrue(calls.allSatisfy { $0.id.hasPrefix("toolu_") && $0.input.text.count > 5 }, name)
            XCTAssertGreaterThan(r.usage.output, 0, name)
            if thinks {
                let signed = r.content.contains { if case .raw(let v) = $0 { return v["type"] == "thinking" && v["signature"]?.string?.isEmpty == false } else { return false } }
                XCTAssertTrue(signed, "\(name): the thinking block keeps its signature")
            }
        }
    }

    func testErrorEventSurfaces() {
        var p = SSEParser(), acc = ResponseAccumulator()
        let e = p.feed(Data(#"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#.utf8 + [10]))
        XCTAssertEqual(e, [.error(type: "overloaded_error", message: "Overloaded")])
        XCTAssertThrowsError(try acc.apply(e[0])) { XCTAssertEqual($0 as? APIError, .overloaded("Overloaded")) }
    }
}

final class RequestTests: XCTestCase {
    func testBodyHasTheShapeOfAppendixA() throws {
        var c = Conversation()
        c.appendUserText("Open example.com")
        c.appendAssistant([.text("Opening."), .toolUse(ToolCall(id: "t1", name: "navigate", input: ["url": "https://example.com"]))])
        c.appendToolResults([ToolResult(id: "t1", content: [.text("url: x")], stub: "s")])
        c.appendAssistant([.toolUse(ToolCall(id: "t2", name: "computer", input: ["action": "screenshot"]))])
        c.appendToolResults([ToolResult(id: "t2", content: [.image(base64: "/9j/"), .text("<system-reminder>x</system-reminder>")], stub: "s")])
        let body = RequestBuilder.body(model: "claude-sonnet-5-6", system: "sys", tools: ToolCatalog.tools(javascript: false), messages: c.messages)
        let v = try JSONValue.parse(body.data)

        XCTAssertEqual(v["model"], "claude-sonnet-5-6")
        XCTAssertEqual(v["max_tokens"], 8192)
        XCTAssertEqual(v["stream"], true)
        XCTAssertEqual(v["tool_choice"], ["type": "auto"])
        XCTAssertEqual(v["system"], [["type": "text", "text": "sys", "cache_control": ["type": "ephemeral"]]])
        let tools = try XCTUnwrap(v["tools"]?.array)
        XCTAssertEqual(tools.map { $0["cache_control"] != nil }, Array(repeating: false, count: tools.count - 1) + [true])
        XCTAssertFalse(tools.contains { $0["name"] == "javascript_tool" })
        XCTAssertTrue(tools.allSatisfy { $0["input_schema"]?["type"] == "object" })
        let m = try XCTUnwrap(v["messages"]?.array)
        XCTAssertEqual(m.map { $0["role"]?.string }, ["user", "assistant", "user", "assistant", "user"])
        XCTAssertEqual(m[1]["content"], [["type": "text", "text": "Opening."], ["type": "tool_use", "id": "t1", "name": "navigate", "input": ["url": "https://example.com"]]])
        XCTAssertEqual(m[4]["content"], [["type": "tool_result", "tool_use_id": "t2", "cache_control": ["type": "ephemeral"], "content": [
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": "/9j/"]], ["type": "text", "text": "<system-reminder>x</system-reminder>"]]]])
        let marked = m.flatMap { $0["content"]?.array ?? [] }.filter { $0["cache_control"] != nil }
        XCTAssertEqual(marked.count, 1)
    }

    func testJavaScriptToolOnlyWhenEnabled() {
        XCTAssertTrue(ToolCatalog.tools(javascript: true).contains { $0["name"] == "javascript_tool" })
    }

    func testLoggedBodyHasNoImageData() {
        let v: JSONValue = ["a": [["type": "base64", "data": "SECRET"]]]
        XCTAssertFalse(AnthropicClient.withoutImages(v).text.contains("SECRET"))
    }
}

@MainActor
final class ClientTests: XCTestCase {
    private var waits: [Double] = []
    private func client() -> AnthropicClient {
        AnthropicClient(protocolClasses: [StubProtocol.self], sleep: { [weak self] s in await MainActor.run { self?.waits.append(s) } }) {
            .init(baseURL: URL(string: "https://api.test")!, apiKey: "k")
        }
    }
    private let overloaded = StubProtocol.Reply(status: 529, body: #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)

    func testRetriesOverloadThenSucceeds() async throws {
        StubProtocol.reset([overloaded, .init(status: 429, headers: ["retry-after": "7"], body: "{}"), SSE.message([SSE.text("hi")], stop: "end_turn")])
        let r = try await client().stream([:])
        XCTAssertEqual(r.content, [.text("hi")])
        XCTAssertEqual(waits, [1, 7])
    }

    func testMidStreamErrorIsRetriedWithoutKeepingPartialText() async throws {
        let broken = StubProtocol.Reply(body: SSE.line(["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]])
            + SSE.line(["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "par"]])
            + SSE.line(["type": "error", "error": ["type": "overloaded_error", "message": "Overloaded"]]))
        StubProtocol.reset([broken, SSE.message([SSE.text("whole")], stop: "end_turn")])
        var seen: [String] = []
        let r = try await client().stream([:]) { seen.append($0) }
        XCTAssertEqual(r.content, [.text("whole")])
        XCTAssertEqual(seen, ["", "par", "", "whole"])
    }

    func testAutoRetriesEightTimesCappedAtThirtySeconds() async {
        StubProtocol.reset(Array(repeating: overloaded, count: 9))
        do { _ = try await client().stream([:], retries: PermissionMode.auto.retries); XCTFail("should fail") }
        catch { XCTAssertEqual(error as? APIError, .overloaded("Overloaded")) }
        XCTAssertEqual(waits, [1, 2, 4, 8, 16, 30, 30, 30])
    }

    func testRejectedKey() async {
        StubProtocol.reset([.init(status: 401, body: #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#)])
        do { _ = try await client().stream([:]); XCTFail("should fail") }
        catch { XCTAssertEqual(error as? APIError, .keyRejected) }
        XCTAssertEqual(StubProtocol.requests.count, 1)
    }

    func testCachedTextCountsLittleTowardTheBudget() {
        var u = Usage()
        u.input = 100; u.output = 50; u.cacheWrite = 200; u.cacheRead = 20_000
        XCTAssertEqual(u.total, 20_350)
        XCTAssertEqual(u.charged, 1_350)
    }

    func testTheSmallModelCountsLittleTowardTheBudget() throws {
        var run = TaskRun(prompt: "p", mode: "ask"), main = Usage(), small = Usage()
        main.input = 1_000; small.input = 20_000
        run.usage = main + small; run.smallUsage = small
        XCTAssertEqual(run.charged, 2_000)
        run.smallUsage = nil
        XCTAssertEqual(run.charged, 21_000, "runs saved before this change")
    }
}
