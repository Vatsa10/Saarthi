import Foundation

/// The message list, kept valid for the API at all times.
struct Conversation: Equatable {
    private(set) var messages: [Message] = []

    init(_ messages: [Message] = []) { self.messages = messages }

    /// Merge rule: user text joins a trailing user message, after its tool results.
    mutating func appendUserText(_ texts: String...) {
        let blocks = texts.filter { !$0.isEmpty }.map(Block.text)
        guard !blocks.isEmpty else { return }
        if messages.last?.role == .user { messages[messages.count - 1].content += blocks }
        else { messages.append(Message(role: .user, content: blocks)) }
        check()
    }

    /// Returns false when nothing worth keeping was received (thinking alone is not a turn).
    @discardableResult
    mutating func appendAssistant(_ blocks: [Block]) -> Bool {
        guard blocks.contains(where: { !$0.isThinking }) else { return false }
        messages.append(Message(role: .assistant, content: blocks))
        return true
    }

    /// Tool calls of the last assistant message that have no results yet.
    var pendingToolCalls: [ToolCall] {
        guard let last = messages.last, last.role == .assistant else { return [] }
        return Self.calls(last)
    }

    mutating func appendToolResults(_ results: [ToolResult]) {
        messages.append(Message(role: .user, content: results.map(Block.toolResult)))
        check()
    }

    /// Answers every pending call: finished ones with their result, the rest with an error.
    mutating func closePending(done: [ToolResult] = [], reason: String) {
        let calls = pendingToolCalls
        guard !calls.isEmpty else { return }
        appendToolResults(calls.map { c in
            done.first { $0.id == c.id } ?? ToolResult(id: c.id, isError: true, content: [.text(reason)], stub: reason)
        })
    }

    /// Required after any edit of `system`, `tools` or an earlier message: thinking is only valid behind the exact text it followed.
    mutating func stripThinking() {
        for i in messages.indices { messages[i].content.removeAll(where: \.isThinking) }
        messages.removeAll { $0.content.isEmpty }
    }

    mutating func editToolResults(_ edit: (Int, inout ToolResult) -> Void) {
        var n = 0
        for m in messages.indices {
            for b in messages[m].content.indices {
                if case .toolResult(var r) = messages[m].content[b] {
                    edit(n, &r)
                    messages[m].content[b] = .toolResult(r)
                    n += 1
                }
            }
        }
        check()
    }

    var toolResults: [ToolResult] {
        messages.flatMap(\.content).compactMap { if case .toolResult(let r) = $0 { return r } else { return nil } }
    }

    private static func calls(_ m: Message) -> [ToolCall] {
        m.content.compactMap { if case .toolUse(let c) = $0 { return c } else { return nil } }
    }

    /// The first broken invariant, or nil. A trailing assistant message may still wait for its results.
    var problem: String? {
        if let f = messages.first, f.role != .user { return "first message is not from the user" }
        for (i, m) in messages.enumerated() {
            if i > 0, messages[i - 1].role == m.role { return "roles do not alternate at \(i)" }
            if m.content.isEmpty { return "empty content at \(i)" }
            for b in m.content {
                if case .text(let t) = b, t.isEmpty { return "empty text block at \(i)" }
                if case .toolResult(let r) = b, r.content.isEmpty { return "empty tool result at \(i)" }
            }
            let results = m.content.compactMap { b -> String? in if case .toolResult(let r) = b { return r.id } else { return nil } }
            let expected = i > 0 ? Self.calls(messages[i - 1]).map(\.id) : []
            if m.role == .user, results != expected { return "tool results do not match tool calls at \(i)" }
        }
        return nil
    }

    private func check() { assert(problem == nil, problem ?? "") }
}
