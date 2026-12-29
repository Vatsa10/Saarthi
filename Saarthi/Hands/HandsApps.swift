import Foundation
import Observation

struct HandsApp: Codable, Equatable, Identifiable {
    var name: String
    var id: String
}

/// The apps Hands may use. Everything else is off limits, and some apps can never be added.
@MainActor @Observable
final class HandsApps {
    static let standard = [HandsApp(name: "Safari", id: "com.apple.mobilesafari"), HandsApp(name: "Chrome", id: "com.google.chrome.ios")]
    private(set) var list: [HandsApp]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        list = defaults.data(forKey: "handsApps").flatMap { try? JSONDecoder().decode([HandsApp].self, from: $0) } ?? Self.standard
    }

    /// Asked again before every action, so a list changed behind our back does not help.
    func allows(_ id: String) -> Bool { list.contains { $0.id == id && !Self.never($0) } }
    func app(_ id: String) -> HandsApp? { list.first { $0.id == id } }
    func named(_ s: String) -> HandsApp? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return list.first { ($0.name.lowercased() == t || $0.id.lowercased() == t) && !Self.never($0) }
    }

    @discardableResult
    func add(_ a: HandsApp) -> Bool {
        guard !Self.never(a) else { return false }
        if !list.contains(where: { $0.id == a.id }) { list.append(a); save() }
        return true
    }
    func remove(_ id: String) { list.removeAll { $0.id == id }; save() }
    private func save() { defaults.set(try? JSONEncoder().encode(list), forKey: "handsApps") }

    private static let neverIDs: Set<String> = [
        "com.apple.passbook", "com.apple.passwords", "com.apple.preferences", "com.apple.springboard", "com.apple.appstore",
        "com.google.paisa.user", "com.google.paisa", "com.phonepe.phonepeapp", "net.one97.paytm", "in.org.npci.upiapp", "com.dreamplug.credapp",
        "com.duosecurity.duomobile", "com.okta.mobile", "com.toopher.authy", "com.agilebits.onepassword-ios", "com.1password.1password"
    ]
    /// Parts of a name or bundle id. Blocking an innocent app is the lesser mistake.
    private static let neverWords = [
        "wallet", "passbook", "password", "passkey", "authenticat", "authy", "otp", "2fa", "mfa", "vault", "keychain", "lastpass", "dashlane", "keeper", "securid", "okta",
        "bank", "pay", "upi", "bhim", "npci", "money", "cash", "financ", "credit", "loan", "invest", "trading", "broker", "stock", "crypto", "coin", "bitcoin", "ledger", "metamask",
        "venmo", "zelle", "revolut", "monzo", "wise", "klarna", "razorpay", "phonepe", "paytm", "paisa", "mobikwik", "freecharge", "dreamplug", "zerodha", "groww", "upstox", "angelone",
        "sbi", "yono", "hdfc", "icici", "axis", "kotak", "pnb", "idfc", "indusind", "canara",
        "settings", "preferences", "app store", "appstore", "saarthi", "ictrl", "xctrunner"
    ]

    /// Wallet, passwords, codes, banking, payments and system settings. Also Saarthi itself: it must not press its own Allow button.
    static func never(_ a: HandsApp) -> Bool {
        let id = a.id.lowercased(), text = id + " " + a.name.lowercased()
        return id.isEmpty || id == Bundle.main.bundleIdentifier?.lowercased() || neverIDs.contains(id) || neverWords.contains { text.contains($0) }
            // Names in other scripts, and CRED, which is too short to search for inside words.
            || a.name.lowercased().split { !$0.isLetter && !$0.isNumber }.contains { ["cred", "duo", "gpay", "bob", "भीम", "बैंक", "भुगतान"].contains(String($0)) }
    }
}
