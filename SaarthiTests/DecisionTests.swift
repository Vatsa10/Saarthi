import WebKit
import XCTest
@testable import Saarthi

/// Answers from a table, and counts how often it was asked.
@MainActor
final class FakeDecisions: DecisionModel {
    var answers: [String: Decision?] = [:]
    private(set) var asked: [(String, String)] = []
    func decide(_ q: Question, context: String) async -> Decision? {
        asked.append((q.name, context))
        return answers[q.name] ?? nil
    }
}

@MainActor
final class DecisionTests: XCTestCase {
    private func model() -> HaikuDecisions {
        HaikuDecisions(client: AnthropicClient(protocolClasses: [StubProtocol.self], sleep: { _ in }) { .init(baseURL: URL(string: "https://api.test")!, apiKey: "k") }) { _ in }
    }
    private func reply(_ c: String) -> StubProtocol.Reply {
        .init(body: (["content": [["type": "tool_use", "id": "t", "name": "choose", "input": ["choice": .string(c)]]], "usage": ["input_tokens": 5, "output_tokens": 3]] as JSONValue).text)
    }

    func testAsksTwiceWithTheOptionsReversed() async {
        StubProtocol.reset([reply("none"), reply("none")])
        let d = await model().decide(.click, context: "x")
        XCTAssertEqual(d, Decision(choice: "none", agreed: true))
        let orders = StubProtocol.requests.compactMap { $0["tools"]?.array?.first?["input_schema"]?["properties"]?["choice"]?["enum"]?.array }
        XCTAssertEqual(orders.count, 2)
        XCTAssertEqual(orders[0], Array(orders[1].reversed()))
        XCTAssertEqual(StubProtocol.requests[0]["thinking"], ["type": "disabled"])
        XCTAssertEqual(StubProtocol.requests[0]["tool_choice"], ["type": "tool", "name": "choose"])
    }

    func testDisagreementErrorAndUnknownAnswer() async {
        StubProtocol.reset([reply("none"), reply("send")])
        let split = await model().decide(.click, context: "x")
        XCTAssertEqual(split?.agreed, false)
        XCTAssertEqual(Set([split?.choice, split?.other]), ["none", "send"])
        StubProtocol.reset([])
        let failed = await model().decide(.click, context: "x")
        XCTAssertNil(failed)
        StubProtocol.reset([reply("maybe")])
        let odd = await model().decide(.complete, context: "x")
        XCTAssertNil(odd)
    }

    /// Renders every labelled case, applies the rules and writes the requests the app would send. evals/decisions/run.py sends them.
    func testWriteContexts() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "evals/decisions")
        guard let cases = try? JSONValue.parse(Data(contentsOf: root.appending(path: "clicks.json"))).array,
              let pages = try? JSONValue.parse(Data(contentsOf: root.appending(path: "pages.json"))).array else { throw XCTSkip("the cases are only on the development machine") }
        XCTAssertGreaterThanOrEqual(cases.count, 150)
        XCTAssertGreaterThanOrEqual(pages.count, 60)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: TabManager.configuration())
        let bridge = PageBridge(webView: web)
        var out: [JSONValue] = []
        for c in cases {
            let id = c["id"]!.string!
            web.loadHTMLString("<!DOCTYPE html><html><head><title>\(id)</title></head><body><main>\(c["html"]!.string!)</main></body></html>", baseURL: URL(string: "https://shop.test/page"))
            try await eventually(id) {
                guard web.title == id, !web.isLoading else { return false }
                return (try? await bridge.call("quietMs"))?["ok"]?.bool == true
            }
            let tree = try await bridge.call("readPage", [["filter": "interactive"]])["tree"]?.string ?? ""
            let refs = tree.matches(of: /(button|link|switch) .*\[(ref_\d+)\]|(button|link|switch) \[(ref_\d+)\]/).map { String($0.output.2 ?? $0.output.4 ?? "") }
            let ref = try XCTUnwrap(refs.last, "\(id)\n\(tree)")
            let rule = try await bridge.call("riskOf", [ref])["category"] ?? .null
            let text = "site: shop.test\n" + (try await bridge.call("pressContext", [ref])["text"]?.string ?? "")
            out.append(["id": .string(id), "label": c["label"]!, "rules": rule, "context": .string(text),
                        "body": HaikuDecisions.body(.click, context: text, reversed: false), "reversed": HaikuDecisions.body(.click, context: text, reversed: true)])
        }
        let flags = pages.map { p -> JSONValue in
            ["id": p["id"]!, "label": p["label"]!, "title": p["title"]!, "body": HaikuDecisions.body(.page, context: "title: \(p["title"]!.string!)\n\(p["text"]!.string!)", reversed: false)]
        }
        try (["clicks": .array(out), "pages": .array(flags)] as JSONValue).data.write(to: root.appending(path: "contexts.json"))
    }
}
