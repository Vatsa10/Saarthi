import Foundation

struct ChatItem: Identifiable, Equatable, Codable {
    enum Kind: String, Codable { case user, assistant, tool, note }
    var id = UUID()
    var kind: Kind
    var text: String
    var failed = false
}

/// Everything needed to continue a chat after a restart.
struct Chat: Equatable {
    var conversation = Conversation()
    /// Fixed when the chat starts; see SystemPrompt.
    var system = SystemPrompt.text
    var javascript = false
    /// Works in the phone's apps instead of the browser. Fixed for the life of the chat, like its tools.
    var hands = false
    /// The user's own messages, kept word for word through summaries.
    var userTexts: [String] = []
    var items: [ChatItem] = []
    var usage = Usage()
    var context = ContextManager()
    /// Survive compaction and summaries word for word.
    var todo: [TodoItem] = []
    var notes: [Note] = []
}

struct ChatStore {
    var url: URL = URL.applicationSupportDirectory.appending(path: "chat.json")

    private struct File: Codable {
        struct Entry: Codable { var role: Message.Role; var content: [JSONValue]; var stubs: [String] }
        var messages: [Entry]
        var system: String
        var javascript: Bool
        var hands: Bool?
        var userTexts: [String]
        var items: [ChatItem]
        var usage: Usage
        var todo: [TodoItem]?
        var notes: [Note]?
    }

    /// Images become stubs on disk. That edits history, so thinking is dropped from the saved copy when there were any.
    func save(_ chat: Chat) {
        var c = chat.conversation
        var hadImage = false
        c.editToolResults { _, r in
            r.content = r.content.map { if case .image = $0 { hadImage = true; return .text(r.stub) } else { return $0 } }
        }
        if hadImage { c.stripThinking() }
        let f = File(messages: c.messages.map { m in
            .init(role: m.role, content: m.content.map(\.json), stubs: m.content.map { if case .toolResult(let r) = $0 { return r.stub } else { return "" } })
        }, system: chat.system, javascript: chat.javascript, hands: chat.hands, userTexts: chat.userTexts, items: chat.items, usage: chat.usage, todo: chat.todo, notes: chat.notes)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(f).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { print("chat not saved: \(error.localizedDescription)") }
    }

    func load() -> Chat? {
        guard let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: d) else { return nil }
        let messages = f.messages.map { m in Message(role: m.role, content: zip(m.content, m.stubs).map { Self.block($0, stub: $1) }) }
        var c = Conversation(messages)
        guard c.problem == nil else { return nil }
        c.closePending(reason: "the app restarted; the page may have changed, read it again")
        return Chat(conversation: c, system: f.system, javascript: f.javascript, hands: f.hands ?? false, userTexts: f.userTexts, items: f.items, usage: f.usage, todo: f.todo ?? [], notes: f.notes ?? [])
    }

    func clear() { try? FileManager.default.removeItem(at: url) }

    private static func block(_ v: JSONValue, stub: String) -> Block {
        switch v["type"]?.string {
        case "text": return .text(v["text"]?.string ?? "")
        case "tool_use": return .toolUse(ToolCall(id: v["id"]?.string ?? "", name: v["name"]?.string ?? "", input: v["input"] ?? .object([:])))
        case "tool_result":
            return .toolResult(ToolResult(id: v["tool_use_id"]?.string ?? "", isError: v["is_error"]?.bool ?? false,
                                          content: (v["content"]?.array ?? []).map { block($0, stub: "") }, stub: stub))
        default: return .raw(v)
        }
    }
}
