import AppIntents
import Foundation

extension Notification.Name {
    static let startTask = Notification.Name("saarthi.startTask")
}

/// Opens Saarthi ready for a request: from Control Center, the Action button, Shortcuts or Siri.
struct StartTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask Saarthi"
    static var description = IntentDescription("Opens Saarthi with the keyboard ready for a task.")
    static var openAppWhenRun = true
    /// The app may still be starting when the intent runs.
    @MainActor static var pending = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            Self.pending = true
            NotificationCenter.default.post(name: .startTask, object: nil)
        }
        return .result()
    }
}
