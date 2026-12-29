#if DEBUG
import Foundation
import Network

/// Loopback HTTP endpoint for `evals/run.py`, so that runs do not relaunch the app. Debug builds only, and only when `-debugPort` and
/// `-debugToken` are given at launch. Web pages cannot use it: they do not know the token. After stardive's `DebugServer`; see NOTICE.
///
///     GET  /status   {"state": "idle"}
///     POST /task     JSON object of launch arguments: evalTaskId, e2ePrompt, startURL, ...
///     POST /cancel   stops the task
@MainActor
final class DebugServer {
    private let token: String
    private let state: () -> String
    private let start: ([String: Any]) -> Void
    private let cancel: () -> Void
    private var listener: NWListener?

    init(token: String, state: @escaping () -> String, start: @escaping ([String: Any]) -> Void, cancel: @escaping () -> Void) {
        self.token = token
        self.state = state
        self.start = start
        self.cancel = cancel
    }

    func listen(on port: UInt16) throws {
        let p = NWParameters.tcp
        p.requiredInterfaceType = .loopback
        p.allowLocalEndpointReuse = true
        let l = try NWListener(using: p, on: NWEndpoint.Port(rawValue: port)!)
        l.newConnectionHandler = { [weak self] c in
            c.start(queue: .main)
            MainActor.assumeIsolated { self?.read(c, Data()) }
        }
        l.start(queue: .main)
        listener = l
    }

    func close() { listener?.cancel() }

    private func read(_ c: NWConnection, _ sofar: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                let all = sofar + (data ?? Data())
                if let (status, body) = self.answer(all) {
                    let head = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
                    c.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in c.cancel() })
                } else if done || error != nil || all.count > 262_144 { c.cancel() }
                else { self.read(c, all) }
            }
        }
    }

    /// Nil until the whole request has arrived.
    private func answer(_ data: Data) -> (String, String)? {
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            let p = l.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if p.count == 2 { headers[p[0].lowercased()] = p[1] }
        }
        let body = data[split.upperBound...]
        guard body.count >= Int(headers["content-length"] ?? "0") ?? 0 else { return nil }
        guard headers["x-saarthi-token"] == token else { return ("403 Forbidden", "{}") }
        switch lines[0].split(separator: " ").prefix(2).joined(separator: " ") {
        case "GET /status": break
        case "POST /cancel": cancel()
        case "POST /task":
            guard state() == "idle" else { return ("409 Conflict", "{}") }
            guard let args = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return ("400 Bad Request", "{}") }
            start(args)
        default: return ("404 Not Found", "{}")
        }
        return ("200 OK", "{\"state\": \"\(state())\"}")
    }
}
#endif
