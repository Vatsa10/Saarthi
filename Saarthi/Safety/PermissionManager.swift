import Foundation
import Observation

struct Card: Identifiable {
    enum Kind {
        case site(host: String, action: String)
        case script(host: String, code: String)
        case risk(Risk, host: String)
        case plan(domains: [String], steps: [String])
        case checkIn(title: String, message: String)
        case phone(host: String, saved: String)
        case code(host: String)
    }
    let id = UUID()
    var kind: Kind
}

enum Answer: Equatable { case once, always, deny, approve, reject(String), number(String) }

/// Site grants and the approval cards. The loop waits on `ask`; the page cannot reach any of this.
@MainActor @Observable
final class PermissionManager {
    var mode: PermissionMode
    private(set) var card: Card?
    private(set) var cardsShown = 0
    private(set) var alwaysHosts: Set<String>

    /// Seconds until an open question counts as answered with no.
    @ObservationIgnored var answerWithin = 90.0
    /// The last question ended without an answer.
    @ObservationIgnored private(set) var unanswered = false
    @ObservationIgnored private var continuation: CheckedContinuation<Answer, Never>?
    @ObservationIgnored private var taskHosts: Set<String> = []
    @ObservationIgnored private var planHosts: Set<String> = []
    @ObservationIgnored private var scriptHosts: Set<String> = []
    @ObservationIgnored private let defaults: UserDefaults
    /// Told when a card opens and when it is answered.
    @ObservationIgnored var onCard: (Bool) -> Void = { _ in }
    /// Debug evaluation runs only: nobody is there to answer, so these answers are given in order and then repeated.
    @ObservationIgnored var scriptedAnswers: [Answer] = []
    /// Debug end-to-end runs only.
    @ObservationIgnored var autoApproveHost: String?

    init(mode: PermissionMode = .ask, defaults: UserDefaults = .standard) {
        self.mode = mode
        self.defaults = defaults
        alwaysHosts = Set(defaults.stringArray(forKey: "alwaysHosts") ?? [])
        scriptHosts = Set(defaults.stringArray(forKey: "scriptHosts") ?? [])
    }

    /// "Allow once" lasts until the next user message.
    func beginTask() { taskHosts = [] }
    func beginChat() { taskHosts = []; planHosts = [] }

    func isGranted(_ host: String) -> Bool {
        mode == .auto || host == autoApproveHost || alwaysHosts.contains(host) || taskHosts.contains(host) || planHosts.contains(host)
    }

    /// Whether the site may be used without asking. A nil host is a blank tab.
    func isOpen(_ host: String?) -> Bool { host.map(isGranted) ?? true }

    /// `action` completes "Saarthi wants to …", for example "read example.com". A nil host is a blank tab.
    func allow(host: String?, action: String) async -> Bool {
        guard let host, !isGranted(host) else { return true }
        switch await ask(.site(host: host, action: action)) {
        case .once: taskHosts.insert(host); return true
        case .always: alwaysHosts.insert(host); save(); return true
        default: return false
        }
    }

    /// Asked every time, in every mode, on every site.
    func approve(_ risk: Risk, host: String) async -> Bool { await ask(.risk(risk, host: host)) == .approve }

    /// Code that reads what identifies the user, sends something out or presses things. "Always" on a site does not cover it.
    /// shortcut: looks for words, so code that hides them passes; the page's own code can do as much without us.
    static func touchesPrivate(_ code: String) -> Bool {
        code.range(of: #"cookie|storage|indexeddb|password|credential|captcha|fetch|xmlhttp|sendbeacon|websocket|submit|click|dispatchevent|\.value\s*=[^=]|location|window\s*\.\s*open|eval|function\s*\(\s*["'`]|atob|fromcharcode|\\[ux]|\bsrc\b|srcset|\.href\s*=[^=]|createelement|innerhtml|outerhtml|insertadjacent|import\s*\(|eventsource|worker|postmessage|setattribute|document\s*\[|window\s*\[|globalthis|navigator"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func approveScript(host: String, code: String) async -> Bool {
        if scriptHosts.contains(host), !Self.touchesPrivate(code) { return true }
        switch await ask(.script(host: host, code: code)) {
        case .once, .approve: return true
        case .always: scriptHosts.insert(host); save(); return true
        default: return false
        }
    }

    /// Returns nil when approved, otherwise the user's note.
    func approvePlan(domains: [String], steps: [String]) async -> String? {
        if mode == .auto { return nil }
        switch await ask(.plan(domains: domains, steps: steps)) {
        case .approve: planHosts.formUnion(domains.compactMap(Host.normalise)); return nil
        case .reject(let note): return note
        default: return ""
        }
    }

    func checkIn(title: String, message: String) async -> Bool { await ask(.checkIn(title: title, message: message)) == .approve }

    /// The number the user lets this site have; nil is a no. Asked every time.
    func phone(host: String, saved: String) async -> String? {
        guard case .number(let n) = await ask(.phone(host: host, saved: saved)) else { return nil }
        let digits = n.filter { $0.isASCII && $0.isNumber }
        return (7...15).contains(digits.count) ? digits : nil
    }

    /// Waits while the user puts a code into the page. The caller answers with approve when it is in.
    func code(host: String) async -> Bool { await ask(.code(host: host), within: 180) == .approve }

    func answer(_ a: Answer) {
        if card != nil { card = nil; onCard(false) }
        let c = continuation
        continuation = nil
        c?.resume(returning: a)
    }

    func revoke(_ host: String) {
        alwaysHosts.remove(host)
        scriptHosts.remove(host)
        save()
    }
    var standingHosts: [String] { alwaysHosts.union(scriptHosts).sorted() }

    private func ask(_ kind: Card.Kind, within: Double? = nil) async -> Answer {
        unanswered = false
        if Task.isCancelled { return .deny }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                // Stop may have arrived between the check above and here.
                if Task.isCancelled { c.resume(returning: .deny); return }
                continuation = c
                cardsShown += 1
                let asked = Card(kind: kind)
                card = asked
                onCard(true)
                let limit = max(within ?? 0, answerWithin)
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
                    guard let self, self.card?.id == asked.id else { return }
                    self.unanswered = true
                    self.answer(.deny)
                }
                if let next = scriptedAnswers.first {
                    if scriptedAnswers.count > 1 { scriptedAnswers.removeFirst() }
                    // Long enough for the step screenshot and for a watching person to see the card.
                    Task { try? await Task.sleep(nanoseconds: 2_000_000_000); self.answer(next) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.answer(.deny) }
        }
    }

    private func save() {
        defaults.set(alwaysHosts.sorted(), forKey: "alwaysHosts")
        defaults.set(scriptHosts.sorted(), forKey: "scriptHosts")
    }
}
