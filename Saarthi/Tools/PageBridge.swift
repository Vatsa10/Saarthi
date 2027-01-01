import UIKit
import JavaScriptCore
import WebKit

/// Calls PageAgent.js in its private world and takes screenshots.
@MainActor
struct PageBridge {
    struct Failure: Error { var message: String; var timedOut = false }
    let webView: WKWebView

    /// Every page function returns a JSON string.
    func call(_ function: String, _ args: [Any] = []) async throws -> JSONValue {
        let source = "if (!window.__Saarthi) return '{\"ok\":false,\"error\":\"the page is not ready; try again\"}'; return await window.__Saarthi[fn](...args);"
        let r = try await run(source, ["fn": function, "args": args], world: TabManager.world)
        guard let s = r as? String, let v = try? JSONValue.parse(Data(s.utf8)) else { throw Failure(message: "the page did not answer") }
        return v
    }

    /// True when the code is one expression. This only parses it: it is never called, and there is no page here.
    static func isExpression(_ code: String) -> Bool {
        guard let c = JSContext() else { return false }
        c.evaluateScript("(async () => (\(code)\n))")
        return c.exception == nil
    }

    /// The mistake in code that cannot run, found before the user is asked about it.
    static func syntaxError(_ code: String) -> String? {
        guard !isExpression(code.trimmingCharacters(in: CharacterSet(charactersIn: "; \n\t"))), let c = JSContext() else { return nil }
        c.evaluateScript("(async () => { \(code)\n })")
        return c.exception?.toString()
    }

    /// `javascript_tool` only: runs in the page's own world.
    func pageScript(_ code: String) async throws -> String {
        let trimmed = code.trimmingCharacters(in: CharacterSet(charactersIn: "; \n\t"))
        let body = Self.isExpression(trimmed) ? "return (\(trimmed)\n)" : code
        let r = try await run("const v = await (async () => { \(body)\n })(); return v === undefined ? 'undefined' : (JSON.stringify(v) ?? String(v));", [:], world: .page)
        let s = r as? String ?? "undefined"
        return s.count <= 16_000 ? s : "\(s.prefix(16_000))\n(cut at 16000 of \(s.count) characters; return less, or work the answer out in the script)"
    }

    /// WebKit never answers for a page that has not painted yet.
    func image(_ config: WKSnapshotConfiguration? = nil) async throws -> UIImage {
        try await within("the page has not drawn anything yet; wait or read it instead") { finish in
            webView.takeSnapshot(with: config) { image, error in
                finish(image.map(Result.success) ?? .failure(Failure(message: error?.localizedDescription ?? "no screenshot")))
            }
        }
    }

    private func run(_ source: String, _ args: [String: Any], world: WKContentWorld) async throws -> Any? {
        try await within("the page did not answer in 10 seconds") { finish in
            webView.callAsyncJavaScript(source, arguments: args, in: nil, in: world) { r in
                switch r {
                case .success(let v): finish(.success(v))
                case .failure(let e):
                    let detail = (e as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                    finish(.failure(Failure(message: detail ?? e.localizedDescription)))
                }
            }
        }
    }

    /// A page can hang or navigate away mid-call; the continuation must still end, and only once.
    private func within<T>(_ timeout: String, _ start: (@escaping (Result<T, Error>) -> Void) -> Void) async throws -> T {
        let once = Once()
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
            func finish(_ r: Result<T, Error>) {
                guard !once.done else { return }
                once.done = true
                c.resume(with: r)
            }
            start(finish)
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { finish(.failure(Failure(message: timeout, timedOut: true))) }
        }
    }

    struct Scale: Equatable {
        /// Screenshot pixels per CSS pixel, and the visual viewport's offset in the page viewport.
        var factor = 1.0, dx = 0.0, dy = 0.0
        func css(_ x: Double, _ y: Double) -> [String: Double] { ["x": x / factor + dx, "y": y / factor + dy] }
    }

    static let shotWidth = 780.0

    func snapshot() async throws -> (UIImage, Scale) {
        _ = try? await call("clearHighlight")
        let v = try await call("viewport")
        guard let w = v["width"]?.double, w > 0 else { throw Failure(message: "the page has no size") }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = true
        // A picture would show the model what the page text keeps from it. When the fields cannot be checked, there is no picture.
        let veiled = try await call("veil", [true])["count"]?.int ?? 0
        defer { if veiled > 0 { Task { _ = try? await call("veil", [false]) } } }
        let image = try await image(config)
        return (image, Scale(factor: Self.shotWidth / w, dx: v["x"]?.double ?? 0, dy: v["y"]?.double ?? 0))
    }

    static func jpeg(_ image: UIImage, crop: CGRect? = nil) -> String? {
        let full = CGSize(width: shotWidth, height: (shotWidth * image.size.height / max(image.size.width, 1)).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        // A crop is drawn at twice its size. A whole screen is packed tighter, because every later request sends it again.
        let out = crop.map { CGSize(width: $0.width * 2, height: $0.height * 2) } ?? full
        let data = UIGraphicsImageRenderer(size: out, format: format).jpegData(withCompressionQuality: crop == nil ? 0.35 : 0.6) { _ in
            if let crop { image.draw(in: CGRect(x: -crop.minX * 2, y: -crop.minY * 2, width: full.width * 2, height: full.height * 2)) }
            else { image.draw(in: CGRect(origin: .zero, size: full)) }
        }
        return data.isEmpty ? nil : data.base64EncodedString()
    }
}

private final class Once { var done = false }
