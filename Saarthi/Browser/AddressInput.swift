import Foundation

enum AddressInput {
    /// Address bar text: a URL, a bare host, or a search.
    static func url(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let looksLikeHost = !t.contains(" ") && (t.contains(".") || t.hasPrefix("localhost"))
        if t.contains("://") || looksLikeHost, let u = webURL(t) { return u }
        var c = URLComponents(string: "https://duckduckgo.com/")
        c?.queryItems = [URLQueryItem(name: "q", value: t)]
        return c?.url
    }

    /// http and https only; adds https:// when the scheme is missing.
    static func webURL(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: t.contains("://") ? t : "https://" + t), let s = u.scheme?.lowercased(), ["http", "https"].contains(s),
              Host.of(u) != nil else { return nil }
        return u
    }
}
