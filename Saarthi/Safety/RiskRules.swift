import Foundation

enum PermissionMode: String, CaseIterable, Identifiable {
    case ask, plan, auto
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ask: return "Ask before acting"
        case .plan: return "Follow a plan"
        case .auto: return "Auto"
        }
    }
    /// Steps between check-ins; nil means no check-in.
    var stepLimit: Int? { self == .auto ? nil : 50 }
    var retries: Int { self == .auto ? 8 : 4 }
}

/// A risky target found by the page script. `token` proves to the script which target was approved.
struct Risk: Equatable {
    var category: String
    var name: String
    var token: String

    init(navigationTo url: URL, category: String) {
        self.category = category
        name = (Host.of(url) ?? "") + url.path()
        token = ""
    }

    init?(_ v: JSONValue) {
        guard let c = v["category"]?.string, let t = v["token"]?.string else { return nil }
        category = c; name = v["name"]?.string ?? ""; token = t
    }

    var explanation: String {
        switch category {
        case "purchase": return "This looks like a purchase."
        case "send": return "This looks like it sends or posts something."
        case "delete": return "This looks like it deletes or cancels something."
        case "form": return "The last action sends a form to this address."
        default: return "This looks like a sign-in or account change."
        }
    }
}

/// Notices the same call giving the same result again and again.
struct LoopGuard {
    enum Verdict { case ok, warn, stop }
    private var last: String?
    private(set) var count = 0

    mutating func record(_ call: ToolCall, _ result: ToolResult) -> Verdict {
        let images = result.content.map { b -> String in if case .image(let d) = b { return String(d.hashValue) } else { return "" } }.joined()
        let key = [call.name, call.input.text, result.text, images, String(result.isError)].joined(separator: "\u{1}")
        count = key == last ? count + 1 : 1
        last = key
        return count >= 6 ? .stop : count >= 3 ? .warn : .ok
    }
    static let reminder = "<system-reminder>You have made this same call several times and the result has not changed. You are repeating yourself. Try a different approach, or stop and tell the user what is blocking you.</system-reminder>"
}

/// Native twin of `urlRisk` in PageAgent.js, for navigations that scripts start.
enum NavigationRisk {
    private static let words: [String: String] = [
        "checkout": "purchase", "payment": "purchase", "payments": "purchase", "pay": "purchase", "paynow": "purchase", "billing": "purchase", "purchase": "purchase",
        "placeorder": "purchase", "orderconfirm": "purchase", "confirmorder": "purchase", "subscribe": "purchase",
        "delete": "delete", "deactivate": "delete", "unsubscribe": "delete"
    ]
    private static let extensions: Set<String> = ["htm", "html", "php", "asp", "aspx", "jsp", "do"]

    static func category(_ url: URL) -> String? {
        for segment in url.path(percentEncoded: false).split(separator: "/") {
            let parts = segment.replacing(/([a-z])([A-Z])/) { "\($0.output.1)-\($0.output.2)" }.lowercased()
                .split { "-_.+ ".contains($0) }.map(String.init).filter { !extensions.contains($0) }
            // Longer segments are article slugs such as /how-to-delete-a-file.
            guard parts.count <= 3 else { continue }
            if let c = words[parts.joined()] ?? parts.lazy.compactMap({ words[$0] }).first { return c }
            if parts.contains("order"), parts.contains("confirm") || parts.contains("place") { return "purchase" }
        }
        return nil
    }
}

enum Host {
    static func of(_ url: URL?) -> String? {
        guard let h = url?.host()?.lowercased(), !h.isEmpty else { return nil }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }
    /// Accepts "example.com", "www.example.com" or a full URL.
    static func normalise(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return of(URL(string: t.contains("://") ? t : "https://" + t))
    }
}
