import Foundation

/// Gives a call to the browser or to Hands, by the kind of the chat. The catalog of a chat holds the tools of one of them only.
@MainActor
final class ToolRouter: ToolRunning {
    private let browser: ToolRunning, hands: ToolRunning
    private let isHands: () -> Bool

    init(browser: ToolRunning, hands: ToolRunning, isHands: @escaping () -> Bool) {
        self.browser = browser
        self.hands = hands
        self.isHands = isHands
    }

    private var tools: ToolRunning { isHands() ? hands : browser }
    func beginTask() { tools.beginTask() }
    func beginReply() { tools.beginReply() }
    func run(_ call: ToolCall) async throws -> ToolResult { try await tools.run(call) }
}
