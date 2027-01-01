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
    /// What the user has to see to decide: the amount to pay, or the text that would be sent.
    var detail = ""
    /// An address that would open, not a control.
    var opens = false

    init(navigationTo url: URL, category: String) {
        self.category = category
        name = (Host.of(url) ?? "") + url.path()
        token = ""
        opens = true
    }

    /// From the decision layer or from Hands; the page script does not know this target as risky.
    init(category: String, name: String) { self.category = category; self.name = name; token = "" }

    init?(_ v: JSONValue) {
        guard let c = v["category"]?.string, let t = v["token"]?.string else { return nil }
        category = c; name = v["name"]?.string ?? ""; token = t; detail = v["detail"]?.string ?? ""
    }

    var explanation: String {
        switch category {
        case "purchase": return "This looks like a purchase."
        case "send": return "This looks like it sends or posts something."
        case "delete": return "This looks like it deletes or cancels something."
        case "dialog": return "The page asks this before it goes on. Saarthi would answer OK."
        case "share": return "This address would give something of yours to a site you did not name."
        case "form": return "The last action sends a form to this address."
        case "unknown": return "Saarthi cannot tell what is there."
        default: return "This looks like a sign-in or account change."
        }
    }
}

/// Notices the same call giving the same result again and again.
struct LoopGuard {
    enum Verdict { case ok, warn, stop, fallback, stuck }
    /// Actions in a row that changed nothing, and the last results, to notice going in circles.
    private var idle = 0
    private var idleReply: Int?
    private var trail: [String] = []
    private var last: String?
    private(set) var count = 0
    private var inReply = 0, lastReply: Int?, lastCall = "", ended = false

    /// The rest of a row of equal scrolls in one reply, once the page no longer moves.
    func pointless(_ call: ToolCall, reply: Int) -> Bool { ended && reply == lastReply && call.name + call.input.text == lastCall }

    mutating func record(_ call: ToolCall, _ result: ToolResult, reply: Int? = nil) -> Verdict {
        // Nothing was tried, so it says nothing about being stuck.
        if result.isError, result.text.hasPrefix("not run") { return .ok }
        let images = result.content.map { b -> String in if case .image(let d) = b { return String(d.hashValue) } else { return "" } }.joined()
        let key = [call.name, call.input.text, result.text, images, String(result.isError)].joined(separator: "\u{1}")
        if key != last { count = 1; inReply = 1 }
        // The same call planned several times in one reply is one try: the model has not seen the first result.
        else if reply != nil, reply == lastReply { inReply += 1; return .ok }
        else { count += 1; inReply = 1 }
        last = key
        lastCall = call.name + call.input.text
        lastReply = reply
        ended = result.text.contains("did not move")
        if count >= 6 { return .stop }
        if count >= 3 { return .warn }
        trail = trail.suffix(11) + [key]
        if call.name == "computer" || call.name == "form_input" || call.name.hasPrefix("phone_"), !PageTrust.looks(call) {
            let still = result.isError || result.text.contains("nothing visible changed") || result.text.contains("did not move")
            // Several tries planned in one reply are one attempt: the model has not seen the first fail.
            if !still { idle = 0 } else if reply == nil || reply != idleReply { idle += 1 }
            idleReply = still ? reply : nil
        }
        // First one other route, then the user.
        if idle == 4 || trail.filter({ $0 == key }).count == 4 { return .fallback }
        if idle >= 8 || trail.filter({ $0 == key }).count >= 6 { idle = 0; trail = []; return .stuck }
        return .ok
    }
    static func reminder(_ v: Verdict) -> String? {
        switch v {
        case .ok: return nil
        case .warn, .stop: return reminder
        case .fallback: return "<system-reminder>Your last actions changed nothing or went in a circle. Try one other route now: another element, the site's own search or menu, or the page's address.</system-reminder>"
        case .stuck: return "<system-reminder>You are stuck: the other route did not help either. Stop acting. Tell the user what you tried, what you found so far and what you need from them, then end your turn.</system-reminder>"
        }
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
    /// The part of the host that names the site, so that shop.example.co.in and m.example.co.in count as one.
    /// shortcut: guesses two-part endings such as co.in from their length; use the public suffix list if a grant ever depends on it.
    static func site(_ url: URL) -> String {
        let parts = (of(url) ?? "").split(separator: ".")
        let two = parts.count > 2 && parts[parts.count - 1].count == 2 && parts[parts.count - 2].count <= 3
        return parts.suffix(two ? 3 : 2).joined(separator: ".")
    }
    /// Accepts "example.com", "www.example.com" or a full URL.
    static func normalise(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return of(URL(string: t.contains("://") ? t : "https://" + t))
    }
}
