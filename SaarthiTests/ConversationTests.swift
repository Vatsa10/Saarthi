import XCTest
@testable import Saarthi

final class ConversationTests: XCTestCase {
    private func call(_ id: String) -> Block { .toolUse(ToolCall(id: id, name: "read_page", input: [:])) }

    func testUserTextAfterToolResultsIsMerged() {
        var c = Conversation()
        c.appendUserText("a")
        c.appendAssistant([call("1")])
        c.appendToolResults([ToolResult(id: "1", content: [.text("r")], stub: "s")])
        c.appendUserText("b")
        XCTAssertEqual(c.messages.count, 3)
        XCTAssertEqual(c.messages[2].content.last, .text("b"))
        XCTAssertNil(c.problem)
    }

    func testStopFillsOnlyMissingResults() {
        var c = Conversation()
        c.appendUserText("a")
        c.appendAssistant([call("1"), call("2")])
        c.closePending(done: [ToolResult(id: "1", content: [.text("done")], stub: "s")], reason: "Stopped by the user.")
        XCTAssertEqual(c.toolResults.map(\.isError), [false, true])
        XCTAssertEqual(c.toolResults[1].text, "Stopped by the user.")
        XCTAssertNil(c.problem)
    }

    func testThinkingAloneIsNotATurn() {
        var c = Conversation()
        c.appendUserText("a")
        XCTAssertFalse(c.appendAssistant([.raw(SSE.thinking)]))
        XCTAssertEqual(c.messages.count, 1)
    }

    func testProblemsAreFound() {
        XCTAssertNotNil(Conversation([Message(role: .assistant, content: [.text("x")])]).problem)
        XCTAssertNotNil(Conversation([Message(role: .user, content: [.text("")])]).problem)
        XCTAssertNotNil(Conversation([Message(role: .user, content: [.text("x")]), Message(role: .assistant, content: [call("1")]), Message(role: .user, content: [.text("y")])]).problem)
    }
}

final class ContextTests: XCTestCase {
    private func long(_ n: Int) -> Conversation {
        var c = Conversation()
        c.appendUserText("task")
        for i in 0..<n {
            c.appendAssistant([.raw(SSE.thinking), .toolUse(ToolCall(id: "\(i)", name: "read_page", input: [:]))])
            c.appendToolResults([ToolResult(id: "\(i)", content: i % 2 == 0 ? [.image(base64: "img\(i)")] : [.text("tree \(i)")], stub: "[earlier \(i) removed]")])
        }
        return c
    }
    private func images(_ c: Conversation) -> [String] {
        c.toolResults.flatMap(\.content).compactMap { if case .image(let d) = $0 { return d } else { return nil } }
    }

    func testCompactionKeepsThreeResultsAndOneImage() {
        var c = long(8) // images at 0, 2, 4, 6
        ContextManager.compact(&c)
        XCTAssertNil(c.problem)
        XCTAssertEqual(c.toolResults.prefix(5).map(\.text), (0..<5).map { "[earlier \($0) removed]" })
        XCTAssertEqual(c.toolResults[5].text, "tree 5")
        XCTAssertEqual(c.toolResults[7].text, "tree 7")
        XCTAssertEqual(images(c), ["img6"])
        XCTAssertFalse(c.messages.flatMap(\.content).contains(where: \.isThinking), "thinking is invalid once history changed")
        let once = c
        ContextManager.compact(&c)
        XCTAssertEqual(c, once)
    }

    func testCompactionRunsOnceNotOnEveryStep() {
        var m = ContextManager()
        XCTAssertEqual(m.action(promptTokens: 79_000), .none)
        XCTAssertEqual(m.action(promptTokens: 81_000), .compact)
        XCTAssertEqual(m.action(promptTokens: 90_000), .none)
        XCTAssertEqual(m.action(promptTokens: 95_000), .none)
        XCTAssertEqual(m.action(promptTokens: 131_000), .compact)
    }

    func testSummariseOnlyWhenCompactionWasNotEnough() {
        var m = ContextManager()
        XCTAssertEqual(m.action(promptTokens: 200_000), .compact)
        XCTAssertEqual(m.action(promptTokens: 151_000), .summarise)
    }

    func testStoreReplacesImagesAndSurvivesARestart() {
        let store = ChatStore(url: FileManager.default.temporaryDirectory.appending(path: "chat-\(UUID()).json"))
        defer { store.clear() }
        var chat = Chat()
        chat.conversation = long(3)
        chat.conversation.appendAssistant([.toolUse(ToolCall(id: "x", name: "navigate", input: ["url": "a"]))])
        chat.items = [ChatItem(kind: .user, text: "task")]
        store.save(chat)
        let back = store.load()
        XCTAssertNil(back?.conversation.problem)
        XCTAssertEqual(back?.items, chat.items)
        XCTAssertEqual(images(back!.conversation), [])
        XCTAssertEqual(back?.conversation.toolResults.last?.isError, true, "an unanswered call is closed")
    }
}
