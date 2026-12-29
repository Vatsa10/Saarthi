import Foundation
import Network

/// A tiny HTTP server inside the test runner: fixtures on GET, scripted model replies on POST.
final class MockAPI {
    typealias Reply = (tool: String?, input: [String: Any], text: String)
    private let listener: NWListener
    private let lock = NSLock()
    private var script: [Reply]
    private var count = 0
    var delay = 0.0
    var tokens = 100
    private(set) var port: UInt16 = 0

    init(_ script: [Reply]) throws {
        self.script = script
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] c in c.start(queue: .global()); self?.read(c, Data()) }
        listener.start(queue: .global())
        _ = ready.wait(timeout: .now() + 5)
        port = listener.port?.rawValue ?? 0
    }
    deinit { listener.cancel() }
    var base: String { "http://127.0.0.1:\(port)" }
    func set(_ s: [Reply]) { lock.withLock { script = s } }

    private func read(_ c: NWConnection, _ old: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] d, _, end, _ in
            guard let self else { return }
            let data = old + (d ?? Data())
            if let split = data.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: data[..<split.lowerBound], as: UTF8.self)
                let length = head.lowercased().split(separator: "\r\n").first { $0.hasPrefix("content-length:") }
                    .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                if data.count - split.upperBound >= length { return self.answer(c, head) }
            }
            if !end { self.read(c, data) }
        }
    }

    private func answer(_ c: NWConnection, _ head: String) {
        var type = "text/html; charset=utf-8", body = Data("not found".utf8), wait = 0.0
        if head.hasPrefix("POST") {
            type = "text/event-stream"
            wait = delay
            body = Data(next().utf8)
        } else if let path = head.split(separator: " ").dropFirst().first,
                  let u = Bundle(for: MockAPI.self).resourceURL?.appending(path: "fixtures/\(path.split(separator: "/").last ?? "")"), let d = try? Data(contentsOf: u) { body = d }
        let h = "HTTP/1.1 200 OK\r\ncontent-type: \(type)\r\ncontent-length: \(body.count)\r\nconnection: close\r\n\r\n"
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) { c.send(content: Data(h.utf8) + body, completion: .contentProcessed { _ in c.cancel() }) }
    }

    private func next() -> String {
        let r: Reply = lock.withLock { count += 1; return script.isEmpty ? (nil, [:], "All done.") : script.removeFirst() }
        func line(_ o: [String: Any]) -> String { "data: " + String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self) + "\n\n" }
        var out = line(["type": "message_start", "message": ["usage": ["input_tokens": tokens, "output_tokens": 1]]])
        if let tool = r.tool {
            out += line(["type": "content_block_start", "index": 0, "content_block": ["type": "tool_use", "id": "t\(count)", "name": tool, "input": [:]]])
            out += line(["type": "content_block_delta", "index": 0, "delta": ["type": "input_json_delta", "partial_json": String(decoding: try! JSONSerialization.data(withJSONObject: r.input), as: UTF8.self)]])
        } else {
            out += line(["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]])
            out += line(["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": r.text]])
        }
        return out + line(["type": "content_block_stop", "index": 0]) + line(["type": "message_delta", "delta": ["stop_reason": r.tool == nil ? "end_turn" : "tool_use"], "usage": ["output_tokens": 9]]) + line(["type": "message_stop"])
    }
}
