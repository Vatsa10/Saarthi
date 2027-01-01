import ActivityKit
import Foundation

/// Keeps the Live Activity in step with the loop. The system limits how often it may change.
@MainActor
final class Island {
    private var activity: Activity<TaskActivity>?
    private var shown: TaskActivity.ContentState?
    private var wanted: TaskActivity.ContentState?
    private var flush: Task<Void, Never>?

    /// The state of the loop in the words of the island; nil when nothing runs.
    static func content(_ state: AgentLoop.State, status: String, asking: Bool) -> TaskActivity.ContentState? {
        switch state {
        case .idle: return nil
        case .paused: return .init(phase: .paused, step: "Open Saarthi to go on")
        case .running: return asking ? .init(phase: .waiting, step: "Needs your answer") : .init(phase: .working, step: status.isEmpty ? "Working" : String(status.prefix(60)))
        }
    }

    /// The system keeps the island of a run that ended with the app.
    static func endOld() { for old in Activity<TaskActivity>.activities { Task { await old.end(nil, dismissalPolicy: .immediate) } } }

    func update(_ content: TaskActivity.ContentState?, request: String, failed: Bool) {
        guard let content else { return end(failed) }
        guard content != wanted else { return }
        wanted = content
        if activity == nil {
            // A crash can leave an old one behind.
            Self.endOld()
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            activity = try? Activity.request(attributes: TaskActivity(request: String(request.prefix(120))), content: .init(state: content, staleDate: nil))
            shown = content
            return
        }
        guard flush == nil else { return }
        flush = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            flush = nil
            guard let activity, let wanted, wanted != shown else { return }
            shown = wanted
            await activity.update(.init(state: wanted, staleDate: nil))
        }
    }

    private func end(_ failed: Bool) {
        flush?.cancel()
        flush = nil
        wanted = nil
        shown = nil
        guard let a = activity else { return }
        activity = nil
        let last = TaskActivity.ContentState(phase: failed ? .failed : .done, step: failed ? "Not finished" : "Done")
        Task { await a.end(.init(state: last, staleDate: nil), dismissalPolicy: .after(.now + 60)) }
    }
}
