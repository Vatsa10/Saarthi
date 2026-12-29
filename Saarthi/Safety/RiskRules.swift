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

    init?(_ v: JSONValue) {
        guard let c = v["category"]?.string, let t = v["token"]?.string else { return nil }
        category = c; name = v["name"]?.string ?? ""; token = t
    }

    var explanation: String {
        switch category {
        case "purchase": return "This looks like a purchase."
        case "send": return "This looks like it sends or posts something."
        case "delete": return "This looks like it deletes or cancels something."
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
