import ActivityKit
import AppIntents
import Foundation

/// What the Dynamic Island and the Lock Screen show while a task runs. Used by the app and by the widget extension.
struct TaskActivity: ActivityAttributes {
    enum Phase: String, Codable, Hashable { case working, waiting, paused, done, failed }
    struct ContentState: Codable, Hashable {
        var phase: Phase
        /// The current step, such as "Reading the page".
        var step: String
    }
    /// The user's request, shortened.
    var request: String
}

extension Notification.Name {
    static let stopTask = Notification.Name("saarthi.stopTask")
}

/// Stop in the Dynamic Island. A LiveActivityIntent runs in the app's process, so the notification reaches the running task.
struct StopTaskIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop the Saarthi task"
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { NotificationCenter.default.post(name: .stopTask, object: nil) }
        return .result()
    }
}
