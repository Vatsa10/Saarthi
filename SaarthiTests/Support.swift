import WebKit
import XCTest
@testable import Saarthi

/// Answers requests from a queue of canned responses and records what was sent.
final class StubProtocol: URLProtocol {
    struct Reply { var status = 200; var headers = ["content-type": "text/event-stream"]; var body: String }
    static var replies: [Reply] = []
    static var requests: [JSONValue] = []
    /// Leaves the last reply open, as if the model were still writing.
    static var hang = false
    /// Leaves the first reply open and answers the next request.
    static var stallFirst = false

    static func reset(_ r: [Reply]) { replies = r; requests = []; hang = false; stallFirst = false }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var data = Data(), packed = false
        if let s = request.httpBodyStream {
            s.open()
            var buf = [UInt8](repeating: 0, count: 65536)
            while case let n = s.read(&buf, maxLength: buf.count), n > 0 { data.append(contentsOf: buf[..<n]) }
        }
        packed = request.value(forHTTPHeaderField: "content-encoding") == "gzip"
        Self.requests.append(packed ? ["gzip": .int(data.count)] : (try? JSONValue.parse(data)) ?? .null)
        let r = Self.replies.isEmpty ? Reply(status: 400, body: #"{"error":{"type":"invalid_request_error","message":"no reply left"}}"#) : Self.replies.removeFirst()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: r.status, httpVersion: nil, headerFields: r.headers)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(r.body.utf8))
        if Self.stallFirst { Self.stallFirst = false; return }
        if !(Self.hang && Self.replies.isEmpty) { client?.urlProtocolDidFinishLoading(self) }
    }
}

enum SSE {
    static func message(_ blocks: [JSONValue], stop: String?, input: Int = 10, output: Int = 5) -> StubProtocol.Reply {
        var out = line(["type": "message_start", "message": ["usage": ["input_tokens": .int(input), "output_tokens": 1]]])
        for (i, b) in blocks.enumerated() {
            var start = b, delta: JSONValue?
            if let t = b["text"]?.string { start["text"] = ""; delta = ["type": "text_delta", "text": .string(t)] }
            if let v = b["input"] { start["input"] = [:]; delta = ["type": "input_json_delta", "partial_json": .string(v.text)] }
            out += line(["type": "content_block_start", "index": .int(i), "content_block": start])
            if let delta { out += line(["type": "content_block_delta", "index": .int(i), "delta": delta]) }
            out += line(["type": "content_block_stop", "index": .int(i)])
        }
        if let stop { out += line(["type": "message_delta", "delta": ["stop_reason": .string(stop)], "usage": ["output_tokens": .int(output)]]) + line(["type": "message_stop"]) }
        return .init(body: out)
    }
    static func line(_ v: JSONValue) -> String { "event: x\ndata: \(v.text)\n\n" }
    static func text(_ s: String) -> JSONValue { ["type": "text", "text": .string(s)] }
    static func tool(_ id: String, _ name: String, _ input: JSONValue = [:]) -> JSONValue { ["type": "tool_use", "id": .string(id), "name": .string(name), "input": input] }
    static let thinking: JSONValue = ["type": "thinking", "thinking": "", "signature": "sig"]
}

@MainActor
final class FakeTools: ToolRunning {
    var handler: (ToolCall) async throws -> String = { _ in "ok" }
    private(set) var calls: [ToolCall] = []
    func beginTask() {}
    func beginReply() {}
    func run(_ call: ToolCall) async throws -> ToolResult {
        calls.append(call)
        return ToolResult(id: call.id, content: [.text(try await handler(call))], stub: "[earlier \(call.name) removed]")
    }
}

extension XCTestCase {
    @MainActor
    func eventually(_ what: String = "condition", timeout: Double = 10, _ test: () async throws -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if try await test() { return }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        XCTFail("timed out waiting for \(what)")
        throw CancellationError()
    }

    func freshDefaults() -> UserDefaults {
        let d = UserDefaults(suiteName: "test")!
        d.removePersistentDomain(forName: "test")
        return d
    }
}
