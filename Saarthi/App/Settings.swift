import Foundation
import Observation
import Security

@MainActor @Observable
final class Settings {
    static let models = ["claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"]

    /// Answers when `model` has no capacity.
    static func fallback(for model: String) -> String { model == "claude-opus-5-6" ? "claude-sonnet-5-6" : model == "claude-haiku-5-5" ? "claude-sonnet-5-6" : "claude-haiku-5-5" }

    var model: String { didSet { defaults.set(model, forKey: "model") } }
    var allowJavaScript: Bool { didSet { defaults.set(allowJavaScript, forKey: "allowJavaScript") } }
    /// Tokens per user message; 0 is unlimited.
    var tokenBudget: Int { didSet { defaults.set(tokenBudget, forKey: "tokenBudget") } }
    var autoConfirmed: Bool { didSet { defaults.set(autoConfirmed, forKey: "autoConfirmed") } }
    var askInNotifications: Bool { didSet { defaults.set(askInNotifications, forKey: "askInNotifications") } }
    /// The costs and risks of Hands were shown and accepted.
    var handsAccepted: Bool { didSet { defaults.set(handsAccepted, forKey: "handsAccepted") } }
    var useLocation: Bool { didSet { defaults.set(useLocation, forKey: "useLocation") } }
    /// The user's own number, digits only. In the Keychain, not in the defaults.
    var phone: String { didSet { if phone != oldValue { _ = Keychain.write(phone, Keychain.phone) } } }
    private(set) var hasKey = false

    @ObservationIgnored let baseURL: URL
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Requests go to a scripted server.
    @ObservationIgnored let mock: Bool

    init() {
        model = defaults.string(forKey: "model") ?? "claude-sonnet-5-6"
        allowJavaScript = defaults.bool(forKey: "allowJavaScript")
        tokenBudget = defaults.integer(forKey: "tokenBudget")
        autoConfirmed = defaults.bool(forKey: "autoConfirmed")
        askInNotifications = defaults.bool(forKey: "askInNotifications")
        handsAccepted = defaults.bool(forKey: "handsAccepted")
        useLocation = defaults.object(forKey: "useLocation") as? Bool ?? true
        phone = Keychain.read(Keychain.phone) ?? ""
        var base = URL(string: "https://api.anthropic.com")!
        var mock = false
        #if DEBUG
        if let s = defaults.string(forKey: "apiBaseURL"), let u = URL(string: s) { base = u; mock = true }
        #endif
        baseURL = base
        self.mock = mock
        hasKey = !apiKey.isEmpty
    }

    var apiKey: String {
        #if DEBUG
        // A real key is never sent to another base URL.
        if mock { return "test-key" }
        if let k = Keychain.read(), !k.isEmpty { return k }
        return ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? ""
        #else
        return Keychain.read() ?? ""
        #endif
    }

    @discardableResult
    func saveKey(_ key: String) -> Bool {
        let ok = Keychain.write(key.trimmingCharacters(in: .whitespacesAndNewlines))
        hasKey = !apiKey.isEmpty
        return ok
    }
}

enum Keychain {
    /// The key that lets this app control the phone through Saarthi Hands.
    static let hands = "hands-key"
    static let phone = "phone-number"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Saarthi", kSecAttrAccount as String: account]
    }

    static func read(_ account: String = "anthropic-api-key") -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    /// An empty value removes the key.
    static func write(_ value: String, _ account: String = "anthropic-api-key") -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        if value.isEmpty { return true }
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
