import Foundation
import os

/// Calls the Messages API with URLSession. Retries transient failures; everything else surfaces as `APIError`.
final class AnthropicClient {
    struct Endpoint { var baseURL: URL; var apiKey: String }

    private let session: URLSession
    private let endpoint: () -> Endpoint
    private let sleep: (Double) async throws -> Void
    private let silence: Double
    /// Set when the server refused a compressed body.
    private var plainBodies = false
    private var lastWasPacked = false
    private static let log = Logger(subsystem: "Saarthi", category: "api")

    init(protocolClasses: [AnyClass]? = nil, silence: Double = 25,
         sleep: @escaping (Double) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
         endpoint: @escaping () -> Endpoint) {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 600
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        if let protocolClasses { c.protocolClasses = protocolClasses }
        session = URLSession(configuration: c)
        self.sleep = sleep
        self.silence = silence
        self.endpoint = endpoint
    }

    /// `overloadRetries` is lower when another model can answer instead.
    /// `onText` receives the whole text so far; it restarts from empty when an attempt is retried.
    @MainActor
    func stream(_ body: JSONValue, retries: Int = 4, overloadRetries: Int? = nil, beforeAttempt: () async throws -> Void = {}, onText: (String) -> Void = { _ in }) async throws -> APIResponse {
        var tried = false
        return try await retrying(retries, overloadRetries, beforeAttempt: beforeAttempt) {
            onText("")
            var request = self.request(body)
            // A stream that goes silent early is dropped and asked again. Only the first try is this short, in case the reply is just slow.
            if !tried { request.timeoutInterval = self.silence + Double(request.httpBody?.count ?? 0) / 50_000 }
            tried = true
            let (bytes, response) = try await self.session.bytes(for: request)
            var parser = SSEParser(), acc = ResponseAccumulator(), line = Data(), text = ""
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                for try await b in bytes { line.append(b) }
                throw Self.failure(http, line, body)
            }
            func consume(_ events: [StreamEvent]) throws {
                for e in events {
                    try acc.apply(e)
                    if case .textDelta(_, let s) = e { text += s; onText(text) }
                    if case .blockStart(_, let b) = e, b["type"]?.string == "text", !text.isEmpty { text += "\n\n" }
                }
            }
            for try await b in bytes {
                line.append(b)
                if b == 0x0A {
                    try consume(parser.feed(line))
                    line.removeAll(keepingCapacity: true)
                    if acc.finished { break }
                }
            }
            try consume(parser.feed(line) + parser.finish())
            guard acc.finished || acc.stopReason != nil else { throw APIError.transient("The connection closed early.") }
            return acc.response
        }
    }

    /// A request without streaming. Returns the text and its usage.
    @MainActor
    func complete(_ body: JSONValue, retries: Int = 4, beforeAttempt: () async throws -> Void = {}) async throws -> (text: String, usage: Usage) {
        let m = try await message(body, retries: retries, beforeAttempt: beforeAttempt)
        return (m.content.filter { $0["type"]?.string == "text" }.compactMap { $0["text"]?.string }.joined(), m.usage)
    }

    /// The same, with every content block.
    @MainActor
    func message(_ body: JSONValue, retries: Int = 4, beforeAttempt: () async throws -> Void = {}) async throws -> (content: [JSONValue], usage: Usage) {
        try await retrying(retries, beforeAttempt: beforeAttempt) {
            let (data, response) = try await self.session.data(for: self.request(body))
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Self.failure(http, data, body) }
            let v = try JSONValue.parse(data)
            return (v["content"]?.array ?? [], Usage(v["usage"]))
        }
    }

    @MainActor
    private func retrying<T>(_ retries: Int, _ overloadRetries: Int? = nil, beforeAttempt: () async throws -> Void, _ attempt: () async throws -> T) async throws -> T {
        var n = 0
        while true {
            try await beforeAttempt()
            try Task.checkCancellation()
            var wait: Double?, limit = retries
            let failure: APIError
            do { return try await attempt() }
            catch let e as APIError {
                switch e {
                case .transient: break
                case .badRequest where lastWasPacked && !plainBodies:
                    // Perhaps this server does not take compressed bodies. If it was something else, the same error comes back.
                    plainBodies = true
                    continue
                case .overloaded(_, let seconds): wait = seconds; limit = overloadRetries ?? retries
                default: throw e
                }
                failure = e
            }
            catch let e as URLError {
                if e.code == .cancelled || Task.isCancelled { throw CancellationError() }
                // A dead connection would only stall the next try as well.
                if e.code == .timedOut { await session.flush() }
                guard Self.transientCodes.contains(e.code) else { throw APIError.badRequest(e.localizedDescription) }
                failure = .transient(e.localizedDescription)
            }
            guard n < limit else { throw failure }
            try await sleep(min(wait ?? pow(2, Double(n)), 30))
            n += 1
        }
    }

    private static let transientCodes: Set<URLError.Code> = [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost,
                                                             .cannotFindHost, .dnsLookupFailed, .badServerResponse, .resourceUnavailable]

    private func request(_ body: JSONValue) -> URLRequest {
        let e = endpoint()
        var r = URLRequest(url: e.baseURL.appendingPathComponent("v1/messages"))
        r.httpMethod = "POST"
        r.setValue(e.apiKey, forHTTPHeaderField: "x-api-key")
        r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        let data = body.data
        // Screenshots go up again with every request, so a long task on a slow line waits mostly for the upload.
        if !plainBodies, data.count > 100_000, let small = data.gzipped {
            r.httpBody = small
            r.setValue("gzip", forHTTPHeaderField: "content-encoding")
            lastWasPacked = true
        } else {
            r.httpBody = data
            lastWasPacked = false
        }
        return r
    }

    private static func failure(_ http: HTTPURLResponse, _ data: Data, _ body: JSONValue) -> Error {
        let v = try? JSONValue.parse(data)
        let message = v?["error"]?["message"]?.string ?? "HTTP \(http.statusCode)"
        switch http.statusCode {
        case 401, 403: return APIError.keyRejected
        case 429, 503, 529: return APIError.overloaded(message, retryAfter: http.value(forHTTPHeaderField: "retry-after").flatMap(Double.init))
        case 500, 502, 504: return APIError.transient(message)
        default:
            // `private` keeps page content out of collected logs; the key is a header and never logged.
            log.error("request failed \(http.statusCode): \(message) body: \(withoutImages(body).text, privacy: .private)")
            if message.contains("prompt is too long") || http.statusCode == 413 { return APIError.contextTooLong }
            if message.contains("bound to a different conversation") || (message.contains("signature") && message.contains("thinking")) { return APIError.staleThinking }
            return APIError.badRequest(message)
        }
    }

    static func withoutImages(_ v: JSONValue) -> JSONValue {
        switch v {
        case .array(let a): return .array(a.map(withoutImages))
        case .object(let o):
            if o["type"] == "base64" { return ["type": "base64", "data": "[image removed]"] }
            return .object(o.mapValues(withoutImages))
        default: return v
        }
    }
}
