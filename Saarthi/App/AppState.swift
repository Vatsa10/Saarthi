import Observation
import SwiftUI

/// Wires the parts together.
@MainActor @Observable
final class AppState {
    let settings = Settings()
    let tabs = TabManager()
    let permissions: PermissionManager
    let loop: AgentLoop
    let executor: ToolExecutor

    var showSettings = false
    var confirmAuto = false
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init() {
        let settings = settings, tabs = tabs
        let mode = PermissionMode(rawValue: UserDefaults.standard.string(forKey: "permissionMode") ?? "") ?? .ask
        let permissions = PermissionManager(mode: mode)
        let client = AnthropicClient { .init(baseURL: settings.baseURL, apiKey: settings.apiKey) }
        final class Box { weak var loop: AgentLoop? }
        let box = Box()
        let executor = ToolExecutor(tabs: tabs, permissions: permissions, find: FindTool(client: client) { box.loop?.addUsage($0) })
        executor.javascriptEnabled = { settings.allowJavaScript }
        let loop = AgentLoop(client: client, tools: executor, permissions: permissions, store: ChatStore(), config: .init(
            model: { settings.model },
            tokenBudget: { settings.tokenBudget },
            javascript: { settings.allowJavaScript },
            context: {
                SystemPrompt.context(device: UIDevice.current.model, viewport: tabs.selected.webView.bounds.size, mode: permissions.mode, tabs: tabs.agentTabList)
            }))
        box.loop = loop
        executor.onStatus = { [weak loop] in loop?.status = $0 }
        self.permissions = permissions
        self.loop = loop
        self.executor = executor
        loop.onState = { UIApplication.shared.isIdleTimerDisabled = $0 == .running }
        loop.onKeyRejected = { [weak self] in self?.showSettings = true }
    }

    func send(_ text: String) {
        guard settings.hasKey else { showSettings = true; return }
        tabs.adoptSelected()
        loop.send(text)
    }

    func newChat() async {
        await loop.newChat()
        tabs.beginChat()
    }

    /// Auto needs one confirmation, the first time only.
    func setMode(_ m: PermissionMode) {
        if m == .auto, !settings.autoConfirmed { confirmAuto = true; return }
        permissions.mode = m
        UserDefaults.standard.set(m.rawValue, forKey: "permissionMode")
    }

    func acceptAuto() {
        settings.autoConfirmed = true
        setMode(.auto)
    }

    func scenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            guard loop.isActive else { return }
            loop.setBackground(true)
            backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBackgroundTask() }
        case .active:
            loop.setBackground(false)
            endBackgroundTask()
        default: break
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    #if DEBUG
    /// Launch arguments for the automated runs: -startURL, -e2ePrompt.
    func runLaunchArguments() async {
        let d = UserDefaults.standard
        if let s = d.string(forKey: "startURL"), let u = AddressInput.webURL(s) { tabs.selected.load(u) }
        guard let prompt = d.string(forKey: "e2ePrompt") else { return }
        if permissions.mode != .auto { permissions.autoApproveHost = "127.0.0.1" }
        await newChat()
        send(prompt)
        await loop.finished()
        let u = loop.chat.usage
        let result: JSONValue = [
            "ok": .bool(loop.lastError == nil),
            "finalText": .string(loop.chat.items.last { $0.kind == .assistant }?.text ?? ""),
            "steps": .int(loop.steps),
            "mode": .string(permissions.mode.rawValue),
            "cardsShown": .int(permissions.cardsShown),
            "usage": ["input": .int(u.input), "cacheWrite": .int(u.cacheWrite), "cacheRead": .int(u.cacheRead), "output": .int(u.output)],
            "error": loop.lastError.map(JSONValue.string) ?? .null
        ]
        try? result.data.write(to: URL.documentsDirectory.appending(path: "e2e-result.json"), options: .atomic)
    }
    #endif
}
