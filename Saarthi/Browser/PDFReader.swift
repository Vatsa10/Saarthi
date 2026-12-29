import PDFKit
import WebKit

/// The text of a PDF that a tab shows. The web view draws PDFs itself, so the page script finds no text in them.
@MainActor
enum PDFReader {
    struct Failure: Error { var message: String }

    /// Gets the file again through the web view, with its cookies. Tests replace this.
    static var data: (WKWebView, URL) async throws -> Data = { web, url in try await Fetch().run(web, url) }
    nonisolated static let maxBytes = 40_000_000, maxPages = 400

    static func text(_ web: WKWebView, _ url: URL) async throws -> String {
        let bytes = try await data(web, url)
        let r = await Task.detached { () -> (text: String, pages: Int)? in
            guard let d = PDFDocument(data: bytes), !d.isLocked else { return nil }
            let parts = (0..<min(d.pageCount, maxPages)).compactMap { i in
                (d.page(at: i)?.string?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : "[page \(i + 1) of \(d.pageCount)]\n\($0)" }
            }
            return (parts.joined(separator: "\n\n"), d.pageCount)
        }.value
        guard let r else { throw Failure(message: "this PDF is locked or damaged; tell the user") }
        guard !r.text.isEmpty else { throw Failure(message: "this PDF has \(r.pages) pages and no text, only pictures, so it is probably a scan; take a screenshot to see the part on the screen") }
        return r.text
    }

    /// The lines around the words, each with its page. The same idea as `passages` in the page script.
    nonisolated static func passages(_ text: String, _ words: [String]) -> String {
        let lines = text.components(separatedBy: "\n")
        var keep = Set<Int>(), absent: [String] = []
        for w in words {
            let hits = lines.indices.filter { lines[$0].localizedCaseInsensitiveContains(w) }.prefix(8)
            if hits.isEmpty { absent.append("\"\(w)\"") }
            for i in hits { keep.formUnion(max(0, i - 1)...min(lines.count - 1, i + 2)) }
        }
        var out: [String] = [], last = -1, page = "", told = ""
        for (i, l) in lines.enumerated() {
            if l.hasPrefix("[page ") { page = l }
            guard keep.contains(i) else { continue }
            if i > last + 1 { out.append("...") }
            if page != told, l != page { out.append(page) }
            told = page
            out.append(String(l.prefix(300)))
            last = i
        }
        if !absent.isEmpty { out.append("(not in this PDF's text: \(absent.joined(separator: ", ")). It may use other words.)") }
        return out.joined(separator: "\n")
    }

    /// One download into a temporary file that is deleted at once.
    private final class Fetch: NSObject, WKDownloadDelegate {
        private var done: CheckedContinuation<Data, Error>?
        private var download: WKDownload?
        private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")

        func run(_ web: WKWebView, _ url: URL) async throws -> Data {
            let limit = Task { [weak self] in
                try await Task.sleep(nanoseconds: 45_000_000_000)
                self?.stop("the PDF took too long to load")
            }
            defer { limit.cancel(); try? FileManager.default.removeItem(at: file) }
            return try await withCheckedThrowingContinuation { c in
                done = c
                web.startDownload(using: URLRequest(url: url)) { d in
                    self.download = d
                    d.delegate = self
                }
            }
        }

        private func stop(_ why: String) {
            download?.cancel { _ in }
            finish(.failure(Failure(message: why)))
        }
        private func finish(_ r: Result<Data, Error>) {
            done?.resume(with: r)
            done = nil
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            guard response.expectedContentLength <= Int64(PDFReader.maxBytes) else {
                completionHandler(nil)
                return finish(.failure(Failure(message: "this PDF is too large to read; take screenshots")))
            }
            completionHandler(file)
        }
        func downloadDidFinish(_ download: WKDownload) {
            finish(Result { try Data(contentsOf: file) }.mapError { _ in Failure(message: "the PDF could not be read") })
        }
        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            finish(.failure(Failure(message: "the PDF could not be read: \(error.localizedDescription)")))
        }
    }
}
