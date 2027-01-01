import UserNotifications

/// Shows an open card as a notification with Allow and Don't Allow while the app is not in front. Off until the user turns it on.
@MainActor
final class Questions: NSObject, UNUserNotificationCenterDelegate {
    private static let category = "question", allow = "allow", deny = "deny"
    private let permissions: PermissionManager

    init(permissions: PermissionManager) {
        self.permissions = permissions
        super.init()
    }

    func install() {
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        // Allow needs an unlocked phone; a refusal does not.
        c.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [
            UNNotificationAction(identifier: Self.allow, title: "Allow", options: [.authenticationRequired]),
            UNNotificationAction(identifier: Self.deny, title: "Don\u{2019}t Allow", options: [.destructive])
        ], intentIdentifiers: [])])
    }

    static func requestPermission() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }

    static func text(_ kind: Card.Kind) -> (title: String, body: String) {
        switch kind {
        case .site(let host, let action): return ("Use \(host)?", "Saarthi wants to \(action).")
        case .script(let host, _): return ("Run a script on \(host)?", "Open Saarthi to read the code first.")
        case .risk(let r, let host):
            let title = r.category == "share" ? "Send \(r.name) to \(host)?" : r.category == "dialog" ? "Answer OK to \u{201C}\(r.name.prefix(100))\u{201D}?" : "Press \u{201C}\(r.name.prefix(60))\u{201D}?"
            return (title, "\(r.detail.isEmpty ? (r.category == "purchase" ? "The amount was not found. " : "") : r.detail + ". ")\(r.explanation) On \(host).")
        case .plan: return ("Review the plan", "Saarthi has a plan for your task.")
        case .checkIn(let title, let message): return (title, message)
        case .phone(let host, _): return ("Give your number to \(host)?", "Open Saarthi to answer.")
        case .code(let host): return ("Enter the code from \(host)", "Open Saarthi, tap the code field and then the code above the keyboard.")
        }
    }

    /// Scripts and plans must be read in the app, so their notification has no buttons.
    static func hasButtons(_ kind: Card.Kind) -> Bool {
        // A payment on a page whose amount was not found has to be looked at. Hands has no token: there the notification is the only place to answer.
        if case .risk(let r, _) = kind, r.category == "purchase", r.detail.isEmpty, !r.token.isEmpty { return false }
        switch kind { case .script, .plan, .phone, .code: return false; default: return true }
    }

    func show(_ card: Card) {
        let c = UNMutableNotificationContent(), t = Self.text(card.kind)
        c.title = t.title
        c.body = t.body
        c.sound = .default
        c.userInfo = ["card": card.id.uuidString]
        if Self.hasButtons(card.kind) { c.categoryIdentifier = Self.category }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.category, content: c, trigger: nil))
    }

    /// Tells how a task ended while the app is not in front.
    func tell(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "ended", content: c, trigger: nil))
    }

    /// A browser task stops while the app is away. Told after a moment, so that a glance at another app says nothing.
    func tellWaiting() {
        let c = UNMutableNotificationContent()
        c.title = "Your task is waiting"
        c.body = "Open Saarthi and it goes on where it stopped."
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "waiting", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 8, repeats: false)))
    }
    func clearWaiting() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["waiting"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["waiting"])
    }

    func clear() {
        let c = UNUserNotificationCenter.current()
        c.removeDeliveredNotifications(withIdentifiers: [Self.category])
        c.removePendingNotificationRequests(withIdentifiers: [Self.category])
    }

    /// Only an explicit Allow counts, and only for the card it was asked about. Opening the notification answers nothing.
    func handle(action: String, card id: String?) {
        guard let card = permissions.card, card.id.uuidString == id, Self.hasButtons(card.kind) else { return }
        switch action {
        case Self.allow:
            if case .site = card.kind { permissions.answer(.once) } else { permissions.answer(.approve) }
        case Self.deny: permissions.answer(.deny)
        default: break
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let action = r.actionIdentifier, id = r.notification.request.content.userInfo["card"] as? String
        await handle(action: action, card: id)
    }
}
