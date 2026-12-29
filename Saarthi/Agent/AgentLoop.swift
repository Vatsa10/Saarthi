import Foundation
import Observation

/// The agent loop. The conversation is its only state: unanswered tool calls run next, otherwise a request goes out.
@MainActor @Observable
final class AgentLoop {
    enum State: Equatable { case idle, running, paused }

    struct Config {
        var model: () -> String
        var tokenBudget: () -> Int
        var javascript: () -> Bool
        /// The app's facts for the newest user message.
        var context: () -> String
    }

    private(set) var state = State.idle { didSet { if state != oldValue { onState(state) } } }
    private(set) var chat = Chat()
    private(set) var streaming = ""
    var status = ""
    private(set) var taskTokens = 0
    private(set) var steps = 0
    private(set) var lastError: String?

    @ObservationIgnored let permissions: PermissionManager
    @ObservationIgnored var onState: (State) -> Void = { _ in }
    @ObservationIgnored var onKeyRejected: () -> Void = {}
    @ObservationIgnored private let client: AnthropicClient
    @ObservationIgnored private let tools: ToolRunning
    @ObservationIgnored private let store: ChatStore
    @ObservationIgnored private let config: Config
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var background = false
    @ObservationIgnored private var resumers: [CheckedContinuation<Void, Never>] = []

    init(client: AnthropicClient, tools: ToolRunning, permissions: PermissionManager, store: ChatStore, config: Config) {
        self.client = client
        self.tools = tools
        self.permissions = permissions
        self.store = store
        self.config = config
        if let saved = store.load() { chat = saved }
    }

    var isActive: Bool { state != .idle }

    // MARK: - Control

    func send(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state == .idle, !text.isEmpty else { return }
        permissions.beginTask()
        tools.beginTask()
        let js = config.javascript()
        if js != chat.javascript {
            chat.javascript = js
            chat.conversation.stripThinking()
        }
        // The context goes first so the user's words are the last thing the model reads.
        chat.conversation.appendUserText(config.context(), text)
        chat.userTexts.append(text)
        chat.items.append(ChatItem(kind: .user, text: text))
        store.save(chat)
        taskTokens = 0
        steps = 0
        lastError = nil
        state = background ? .paused : .running
        task = Task { await run() }
    }

    func stop() {
        guard let task else { return }
        task.cancel()
        // A loop waiting for the app to return must wake up to notice.
        wake()
    }

    func finished() async { await task?.value }

    func newChat() async {
        stop()
        await finished()
        permissions.beginChat()
        chat = Chat()
        taskTokens = 0
        steps = 0
        lastError = nil
        store.clear()
    }

    func addUsage(_ u: Usage) {
        chat.usage = chat.usage + u
        taskTokens += u.total
    }

    func setBackground(_ on: Bool) {
        guard on != background else { return }
        background = on
        if on, state == .running {
            state = .paused
            note("Paused while the app was in the background")
        } else if !on {
            if state == .paused { state = .running }
            wake()
        }
    }

    private func wake() {
        let r = resumers
        resumers = []
        r.forEach { $0.resume() }
    }

    private func waitUntilForeground() async throws {
        while background, !Task.isCancelled { await withCheckedContinuation { resumers.append($0) } }
        try Task.checkCancellation()
    }

    private func note(_ s: String) { chat.items.append(ChatItem(kind: .note, text: s)) }

    // MARK: - Loop

    private func run() async {
        defer {
            streaming = ""
            status = ""
            state = .idle
            task = nil
            store.save(chat)
        }
        do { try await loop() }
        catch is CancellationError {
            chat.conversation.closePending(reason: "Stopped by the user.")
            note("Stopped")
        } catch {
            let e = error as? APIError
            chat.conversation.closePending(reason: "The task ended because of an error.")
            lastError = e?.message ?? error.localizedDescription
            note(lastError!)
            if e == .keyRejected { onKeyRejected() }
        }
    }

    private func loop() async throws {
        var sinceCheckIn = 0, cutOffs = 0, hardCompacted = false, thinkingDropped = false
        var budgetEnd = config.tokenBudget()
        var repeats = LoopGuard()

        while true {
            try await waitUntilForeground()

            // Unanswered tool calls first.
            let calls = chat.conversation.pendingToolCalls
            if !calls.isEmpty {
                var done: [ToolResult] = []
                do {
                    for call in calls {
                        try await waitUntilForeground()
                        var r = try await tools.run(call)
                        let verdict = repeats.record(call, r)
                        if verdict != .ok { r.content.append(.text(LoopGuard.reminder)) }
                        done.append(r)
                        chat.items.append(ChatItem(kind: .tool, text: ToolLabel.text(call, r), failed: r.isError))
                        if verdict == .stop {
                            chat.conversation.closePending(done: done, reason: "Not run.")
                            lastError = "Stopped: the same action gave the same result 6 times in a row (\(ToolLabel.text(call, r)))."
                            return note(lastError!)
                        }
                    }
                } catch {
                    chat.conversation.closePending(done: done, reason: error is CancellationError ? "Stopped by the user." : "The tool failed.")
                    throw error
                }
                chat.conversation.appendToolResults(done)
                store.save(chat)
                continue
            }

            // Check-ins before spending more.
            if let limit = permissions.mode.stepLimit, sinceCheckIn >= limit {
                status = "Waiting for you"
                guard await permissions.checkIn(title: "\(limit) steps done", message: "Claude is still working on this task. Continue?") else {
                    try Task.checkCancellation()
                    return note("Stopped after \(steps) steps")
                }
                sinceCheckIn = 0
            }
            if budgetEnd > 0, taskTokens >= budgetEnd {
                status = "Waiting for you"
                guard await permissions.checkIn(title: "Token budget reached", message: "This task has used \(taskTokens.formatted()) tokens. Continue with another \(config.tokenBudget().formatted())?") else {
                    try Task.checkCancellation()
                    return note("Stopped at the token budget")
                }
                budgetEnd = taskTokens + max(config.tokenBudget(), 1)
            }

            status = "Thinking"
            steps += 1
            sinceCheckIn += 1
            let response: APIResponse
            do {
                response = try await client.stream(
                    RequestBuilder.body(model: config.model(), system: chat.system, tools: ToolCatalog.tools(javascript: chat.javascript), messages: chat.conversation.messages),
                    retries: permissions.mode.retries, beforeAttempt: waitUntilForeground) { self.streaming = $0 }
            } catch APIError.contextTooLong where !hardCompacted {
                hardCompacted = true
                ContextManager.compactHard(&chat.conversation)
                continue
            } catch APIError.staleThinking where !thinkingDropped {
                thinkingDropped = true
                chat.conversation.stripThinking()
                continue
            }
            try Task.checkCancellation()
            streaming = ""
            addUsage(response.usage)

            let kept = response.stopReason == "refusal" ? false : chat.conversation.appendAssistant(response.content)
            if kept {
                for case .text(let t) in response.content { chat.items.append(ChatItem(kind: .assistant, text: t)) }
            }
            store.save(chat)

            switch response.stopReason {
            case "tool_use", "pause_turn":
                guard kept else { throw APIError.badRequest("The model returned an empty reply.") }
                cutOffs = 0
            case "max_tokens":
                cutOffs += 1
                chat.conversation.closePending(reason: "Not run: your reply was cut off.")
                guard cutOffs <= 2 else { return note("The reply was too long and was cut off.") }
                chat.conversation.appendUserText("Your reply was cut off. Continue.")
            case "refusal":
                lastError = "Claude declined this request."
                return note(lastError!)
            case "model_context_window_exceeded":
                chat.conversation.closePending(reason: "Not run: the conversation was too long.")
                guard !hardCompacted else { throw APIError.contextTooLong }
                hardCompacted = true
                ContextManager.compactHard(&chat.conversation)
                if kept { chat.conversation.appendUserText("Your reply was cut off. Continue.") }
                continue
            default:
                // end_turn, stop_sequence, or a reason this build does not know.
                chat.conversation.closePending(reason: "Not run.")
                return
            }

            switch chat.context.action(promptTokens: response.usage.prompt) {
            case .none: break
            case .compact: ContextManager.compact(&chat.conversation)
            case .summarise: try await summarise()
            }
        }
    }

    /// Replaces the history with the user's messages, a summary and the current tabs.
    private func summarise() async throws {
        status = "Summarising the conversation"
        // The call the model just asked for is dropped with the history; the summary's next step covers it.
        chat.conversation.closePending(reason: "Not run yet.")
        let body = RequestBuilder.plain(model: config.model(), system: ContextManager.summarySystem,
                                        user: "<transcript>\n\(ContextManager.transcript(chat.conversation))\n</transcript>\n\nSummarise it now.", maxTokens: 8192, thinking: true)
        let reply = try await client.complete(body, retries: permissions.mode.retries, beforeAttempt: waitUntilForeground)
        try Task.checkCancellation()
        addUsage(reply.usage)
        guard !reply.text.isEmpty else { throw APIError.badRequest("The conversation could not be summarised. Start a new chat.") }
        chat.conversation = ContextManager.rebuilt(userTexts: chat.userTexts, summary: reply.text, context: config.context())
        chat.context = ContextManager()
        note("Earlier context was summarised to save space")
        store.save(chat)
    }
}

/// Text of the compact chip shown for each tool call.
enum ToolLabel {
    static func text(_ c: ToolCall, _ r: ToolResult) -> String { r.isError ? "Failed: \(done(c, r))" : done(c, r) }

    private static func done(_ c: ToolCall, _ r: ToolResult) -> String {
        let i = c.input
        func quoted(_ s: String) -> String { s.split(separator: "\"", omittingEmptySubsequences: false).dropFirst().first.map { "\"\($0)\"" } ?? "" }
        let first = r.isError ? "" : quoted(r.text)
        switch c.name {
        case "navigate":
            let u = i["url"]?.string ?? ""
            return u == "back" ? "Went back" : u == "forward" ? "Went forward" : "Opened \(Host.normalise(u) ?? u)"
        case "read_page": return "Read page"
        case "get_page_text": return "Read text"
        case "find": return "Looked for \"\(i["query"]?.string ?? "")\""
        case "form_input": return first.isEmpty ? "Filled a field" : "Filled \(first)"
        case "tabs_context": return "Checked tabs"
        case "tabs_create": return "Opened a tab"
        case "update_plan": return "Proposed a plan"
        case "javascript_tool": return "Ran JavaScript"
        case "computer":
            switch i["action"]?.string {
            case "left_click", "double_click": return "Clicked \(first)"
            case "long_press": return "Long-pressed \(first)"
            case "type": return first.isEmpty ? "Typed" : "Typed in \(first)"
            case "key": return "Pressed \(i["text"]?.string ?? "key")"
            case "scroll", "scroll_to": return "Scrolled"
            case "wait": return "Waited"
            case "zoom": return "Zoomed in"
            default: return "Screenshot"
            }
        default: return c.name
        }
    }
}
