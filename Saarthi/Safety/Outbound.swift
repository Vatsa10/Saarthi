import Foundation

/// A page can tell the model to open an address that carries the user's details to a stranger. This looks at every address the model
/// writes, in every mode. Sites that the user named, or had open when the task began, may get them. The idea is Qutai's; see NOTICE.
/// Links that a page wrote itself and data that was rewritten beyond recognition are not covered.
struct Outbound {
    private var open: Set<String> = []
    /// Codes read on pages, with the sites they were read on.
    private var codes: [String: Set<String>] = [:]

    init(open urls: [URL] = []) { open = Set(urls.map(Host.site)) }

    mutating func read(_ text: String, on url: URL?) {
        guard let url, codes.count < 500 else { return }
        for m in text.matches(of: /(?i)\b(?:code|otp|passcode|pnr|(?:booking|order|reference|confirmation) (?:id|no|number|reference|code))\b[^\n]{0,40}?\b((?=[A-Za-z]*\d)[A-Za-z\d]{4,16})\b/) where !Self.postal(text, m.range.lowerBound) {
            codes[m.output.1.lowercased(), default: []].insert(Host.site(url))
        }
    }

    /// What the address would give away, in words for the user; nil when nothing.
    func carries(_ url: URL, said: [String], phone: String?) -> String? {
        let site = Host.site(url)
        guard !open.contains(site), !Self.named(site, in: said) else { return nil }
        let parts = Self.parts(url)
        let digits = parts.map { $0.filter(\.isNumber) }, flat = parts.map { $0.lowercased() }
        if let p = phone?.filter(\.isNumber).suffix(10), p.count == 10, digits.contains(where: { $0.contains(p) }) { return "your phone number" }
        for token in Self.tokens(said) where token.allSatisfy(\.isNumber) ? digits.contains(where: { $0.contains(token) }) : flat.contains(where: { $0.contains(token) }) { return "\"\(token)\" from your message" }
        for (code, sites) in codes where !sites.contains(site) && flat.contains(where: { $0.contains(code) }) { return "a code from \(sites.sorted().first ?? "another site")" }
        return nil
    }

    private static func postal(_ s: String, _ at: String.Index) -> Bool {
        s[..<at].suffix(8).lowercased().contains(/(pin|postal|zip|area|promo|coupon) ?$/)
    }

    /// Long numbers, mail addresses and mixed codes that the user wrote. Dates, prices and model names are shorter or look different.
    static func tokens(_ said: [String]) -> Set<String> {
        var out: Set<String> = []
        for t in said {
            for m in t.matches(of: /[^\s@,;:<>()]+@[^\s@,;:<>()]+\.[A-Za-z]{2,}/) { out.insert(m.output.lowercased()) }
            for m in t.matches(of: /\+?\d(?:[ \-]?\d){7,}/) {
                let d = m.output.filter(\.isNumber)
                if d.count > 8 || !d.hasPrefix("20") { out.insert(String(d.suffix(10))) }
            }
            for m in t.matches(of: /\b(?=[A-Za-z\-]*\d)(?=[\d\-]*[A-Za-z])[A-Za-z\d\-]{8,}\b/) where m.output.filter(\.isNumber).count >= 3 { out.insert(m.output.lowercased()) }
        }
        return out
    }

    /// The whole domain, or its name as a word of its own: "trendyol.com" does not name yol.com.
    static func named(_ site: String, in said: [String]) -> Bool {
        let all = said.joined(separator: "\n").lowercased()
        let name = String(site.prefix { $0 != "." })
        func whole(_ w: String, _ text: String, dots: Bool) -> Bool {
            text.ranges(of: w).contains { r in
                let before = r.lowerBound == text.startIndex ? nil : text[text.index(before: r.lowerBound)], after = r.upperBound == text.endIndex ? nil : text[r.upperBound]
                let joined = { (c: Character?) in c.map { $0.isLetter || $0.isNumber || $0 == "-" } ?? false }
                if joined(before) || joined(after) { return false }
                guard after == ".", r.upperBound < text.endIndex else { return true }
                let next = text.index(after: r.upperBound)
                return dots || next == text.endIndex || !(text[next].isLetter || text[next].isNumber)
            }
        }
        if whole(site, all, dots: false) { return true }
        let loose = all.replacing(/[\p{L}\p{N}\-]+(?:\.[\p{L}\p{N}\-]+)+/, with: " ")
        return name.count >= 3 && whole(name, loose, dots: false)
    }

    /// The address and its pieces, decoded, also from base64.
    static func parts(_ url: URL) -> Set<String> {
        func decode(_ s: String) -> String {
            var t = s.replacingOccurrences(of: "+", with: " ")
            for _ in 0..<3 { guard let d = t.removingPercentEncoding, d != t else { break }; t = d }
            return t
        }
        let c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // One by one, so that digits of two values are not read as one number.
        var out = Set(url.path(percentEncoded: true).split(separator: "/").map { decode(String($0)) })
        for q in (c?.percentEncodedQuery ?? "").split(separator: "&") + (c?.percentEncodedFragment ?? "").split(separator: "&") { out.insert(decode(String(q.drop { $0 != "=" }.dropFirst()))); out.insert(decode(String(q))) }
        out.insert(url.host() ?? "")
        for p in out { for m in p.matches(of: /[A-Za-z0-9+\/_\-]{12,}={0,2}/) {
            var s = m.output.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "=", with: "")
            s += String(repeating: "=", count: (4 - s.count % 4) % 4)
            if let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8) { out.insert(t) }
        } }
        return out
    }
}
