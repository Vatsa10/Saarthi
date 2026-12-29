import Foundation

struct TodoItem: Codable, Equatable, Identifiable {
    enum Status: String, Codable { case pending, inProgress = "in_progress", done, blocked }
    var id: String
    var text: String
    var status: Status
    var reason: String?

    init(id: String, text: String, status: Status, reason: String? = nil) {
        self.id = id; self.text = text; self.status = status; self.reason = reason
    }
    init?(_ v: JSONValue) {
        guard let id = v["id"]?.string ?? v["id"]?.int.map(String.init), let text = v["text"]?.string,
              let status = v["status"]?.string.flatMap(Status.init) else { return nil }
        self.init(id: id, text: text, status: status, reason: v["reason"]?.string)
    }
}

extension [TodoItem] {
    var text: String { map { "[\($0.status.rawValue)] \($0.id). \($0.text)\($0.reason.map { " (\($0))" } ?? "")" }.joined(separator: "\n") }
}

struct Note: Codable, Equatable {
    var title: String
    var content: String
    var url: String?
}

extension [Note] {
    var text: String { map { "## \($0.title)\n\($0.content)\($0.url.map { "\nSource: \($0)" } ?? "")" }.joined(separator: "\n\n") }
}

/// One user message and everything done for it.
struct TaskRun: Codable, Identifiable, Equatable {
    enum Status: String, Codable {
        case running, paused, waitingUser = "waiting_user", done, failed, stopped
        var isOpen: Bool { [.running, .paused, .waitingUser].contains(self) }
        var title: String { self == .waitingUser ? "Waiting for you" : rawValue.capitalized }
    }
    var id = UUID()
    var prompt: String
    var mode: String
    var status = Status.running
    var created = Date()
    var updated = Date()
    var steps = 0
    var usage = Usage()
    /// The part of `usage` that the small model used: find and the decision layer.
    var smallUsage: Usage? = Usage()
    var todo: [TodoItem] = []
    var notes: [Note] = []
    /// The agent's tabs, active one first.
    var tabURLs: [String] = []
    var items: [ChatItem] = []
    var finalAnswer: String?
    var error: String?
    /// Where this run starts in the chat transcript.
    var firstItem = 0

    /// What the task has used of its budget. The small model costs a twentieth of the main one, so its tokens count as a twentieth.
    var charged: Int {
        let small = smallUsage ?? Usage()
        return usage.charged - small.charged + small.charged / 20
    }
}

/// One JSON file per run.
struct RunStore {
    var folder: URL = URL.applicationSupportDirectory.appending(path: "runs")

    func save(_ r: TaskRun) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(r).write(to: file(r.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { print("run not saved: \(error.localizedDescription)") }
    }

    /// Newest first.
    func all() -> [TaskRun] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { try? JSONDecoder().decode(TaskRun.self, from: Data(contentsOf: $0)) }.sorted { $0.created > $1.created }
    }

    /// The newest run if it was cut off; older open ones are closed.
    func takeInterrupted() -> TaskRun? {
        let runs = all()
        for var r in runs.dropFirst() where r.status.isOpen { r.status = .stopped; save(r) }
        return runs.first.flatMap { $0.status.isOpen ? $0 : nil }
    }

    func delete(_ id: UUID) { try? FileManager.default.removeItem(at: file(id)) }
    func clear() { try? FileManager.default.removeItem(at: folder) }
    private func file(_ id: UUID) -> URL { folder.appending(path: "\(id).json") }
}
