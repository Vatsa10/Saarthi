import Observation
import SwiftUI

/// Wires the parts together.
@MainActor @Observable
final class AppState {
    let settings = Settings()
    let place = Place()
    let tabs = TabManager()
    let permissions: PermissionManager
    let loop: AgentLoop
    let executor: ToolExecutor

    var showSettings = false
    var showHands = false
    let handsApps = HandsApps()
    /// The runner on this iPhone; its key is in the Keychain.
    private(set) var handsClient: RunnerClient?
    /// Names the key without revealing it.
    private(set) var handsFingerprint: String?
    @ObservationIgnored private let hands: HandsExecutor
    @ObservationIgnored private let presence = Presence()
    var confirmAuto = false
    @ObservationIgnored private let island = Island()
    @ObservationIgnored var decisions: DecisionModel?
    /// A short message is being told apart from a command.
    private(set) var routing = false
    @ObservationIgnored private let questions: Questions
    @ObservationIgnored private var inFront = true
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    /// A launch argument in debug builds; always nil in release builds.
    private static func debugInt(_ name: String) -> Int? {
        #if DEBUG
        guard let v = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[name] else { return nil }
        return (v as? String).flatMap(Int.init) ?? v as? Int
        #else
        return nil
        #endif
    }

    /// The model of this run: a debug argument, or the user's choice.
    static func model(_ settings: Settings) -> String {
        #if DEBUG
        if let m = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["model"] as? String { return m }
        #endif
        return settings.model
    }

    private static func applyLimits() {
        ContextManager.compactAbove = debugInt("compactAt") ?? ContextManager.limits.compact
        ContextManager.summariseAbove = debugInt("summariseAt") ?? ContextManager.limits.summarise
        #if DEBUG
        RequestBuilder.effort = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["effort"] as? String
        RequestBuilder.oneCall = debugInt("oneCall") == 1
        #endif
    }

    init() {
        Self.applyLimits()
        let settings = settings, tabs = tabs, place = place
        let mode = PermissionMode(rawValue: UserDefaults.standard.string(forKey: "permissionMode") ?? "") ?? .ask
        let permissions = PermissionManager(mode: mode)
        let client = AnthropicClient { .init(baseURL: settings.baseURL, apiKey: settings.apiKey) }
        final class Box { weak var loop: AgentLoop? }
        let box = Box()
        let executor = ToolExecutor(tabs: tabs, permissions: permissions, find: FindTool(client: client) { box.loop?.addUsage($0, small: true) })
        let decisions = settings.mock ? nil : HaikuDecisions(client: client) { box.loop?.addUsage($0, small: true, decision: true) }
        executor.decisions = decisions
        self.decisions = decisions
        executor.savedPhone = { settings.phone }
        tabs.agentIsWorking = { box.loop?.state == .running }
        executor.userTexts = { box.loop?.chat.userTexts ?? [] }
        executor.savePhone = { settings.phone = $0 }
        executor.javascriptEnabled = { settings.allowJavaScript }
        let hands = HandsExecutor(permissions: permissions, apps: handsApps)
        hands.decisions = decisions
        self.hands = hands
        let handsApps = handsApps
        let router = ToolRouter(browser: executor, hands: hands) { box.loop?.chat.hands == true }
        let loop = AgentLoop(client: client, tools: router, permissions: permissions, store: ChatStore(), config: .init(
            model: { Self.model(settings) },
            fallback: { Settings.fallback(for: Self.model(settings)) },
            tokenBudget: { Self.debugInt("tokenBudget") ?? settings.tokenBudget },
            javascript: { settings.allowJavaScript },
            context: {
                $0.hands ? HandsPrompt.context(mode: permissions.mode, apps: handsApps.list, todo: $0.todo, notes: $0.notes) :
                SystemPrompt.context(device: UIDevice.current.model, viewport: tabs.selected.webView.bounds.size, mode: permissions.mode,
                                     tabs: tabs.agentTabList, todo: $0.todo, notes: $0.notes, place: settings.useLocation ? place.label : nil)
            },
            maxSteps: { Self.debugInt("maxSteps") },
            tabs: { box.loop?.chat.hands == true ? [] : tabs.agentURLs },
            restoreTabs: { if box.loop?.chat.hands != true { tabs.restore($0) } }))
        box.loop = loop
        executor.onStatus = { [weak loop] in loop?.status = $0 }
        hands.onStatus = { [weak loop] in loop?.status = $0 }
        loop.decisions = decisions
        self.permissions = permissions
        questions = Questions(permissions: permissions)
        self.loop = loop
        self.executor = executor
        loop.onState = { [weak self] state in
            UIApplication.shared.isIdleTimerDisabled = state == .running
            self?.showProgress()
            if state == .idle { self?.handsEnded() }
        }
        presence.onLost = { [weak loop] in loop?.stop(.handsAwake) }
        setHandsKey(Keychain.read(Keychain.hands))
        questions.install()
        Island.endOld()
        // Test runs begin with an empty browser.
        if UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain).isEmpty, NSClassFromString("XCTestCase") == nil { tabs.reopen() }
        let mark = permissions.onCard
        permissions.onCard = { [weak self] open in
            mark(open)
            self?.showProgress()
            self?.ask()
        }
        loop.onStatus = { [weak self] in self?.showProgress() }
        NotificationCenter.default.addObserver(forName: .stopTask, object: nil, queue: .main) { [weak loop] _ in MainActor.assumeIsolated { loop?.stop() } }
        loop.onKeyRejected = { [weak self] in self?.showSettings = true }
    }

    /// A question waits in the app; it is also a notification while the app is not in front.
    private func ask() {
        guard settings.askInNotifications || loop.chat.hands else { return }
        if let card = permissions.card, !inFront { questions.show(card) } else { questions.clear() }
    }

    private func showProgress() {
        island.update(Island.content(loop.state, status: loop.status, asking: permissions.card != nil), request: loop.run?.prompt ?? "", failed: loop.lastError != nil)
    }

    /// False when the message was not taken, so it stays in the field.
    @discardableResult
    func send(_ text: String) -> Bool {
        if loop.chat.hands { return startHands(text) }
        sendToBrowser(text)
        return settings.hasKey || LocalCommand(text) != nil
    }

    private func sendToBrowser(_ text: String) {
        if !loop.isActive, let c = LocalCommand(text) {
            Task { loop.record(text, await run(c)) }
            return
        }
        guard settings.hasKey else { showSettings = true; return }
        let words = text.split(whereSeparator: \.isWhitespace).count
        guard !loop.isActive, !routing, let decisions, words > 0, words < 8 else { return start(text) }
        routing = true
        Task {
            let d = await decisions.decide(.route, context: text)
            routing = false
            if let c = d.flatMap({ LocalCommand(choice: $0.choice) }) { loop.record(text, await run(c)) } else { start(text) }
        }
    }

    /// Gives the message to the model, whatever it says.
    func start(_ text: String) {
        guard settings.hasKey else { showSettings = true; return }
        permissions.answerWithin = 90
        tabs.adoptSelected()
        guard usesLocation else { loop.send(text); return }
        // Only the first task waits for the place; later ones use the last known one while it is looked up again.
        if place.label != nil || place.refused { Task { await place.refresh() }; loop.send(text); return }
        routing = true
        Task {
            await place.refresh()
            routing = false
            loop.send(text)
        }
    }

    /// Automated runs have nobody to answer the question iOS asks.
    private var usesLocation: Bool {
        #if DEBUG
        if settings.mock || ["evalTaskId", "e2ePrompt", "debugPort"].contains(where: { UserDefaults.standard.object(forKey: $0) != nil }) { return false }
        #endif
        return settings.useLocation
    }

    /// Does a command without the model and says what happened.
    func run(_ c: LocalCommand) async -> String {
        let t = tabs.selected
        switch c {
        case .stop: return "Nothing is running."
        case .back:
            guard t.webView.canGoBack else { return "There is no page to go back to." }
            t.webView.goBack()
            return "Went back"
        case .reload:
            t.webView.reload()
            return "Reloaded"
        case .scrollDown, .scrollUp:
            let r = try? await PageBridge(webView: t.webView).call("scroll", [NSNull(), c == .scrollDown ? "down" : "up", 0.8])
            return r?["moved"]?.int ?? 0 == 0 ? "The page does not scroll further." : c == .scrollDown ? "Scrolled down" : "Scrolled up"
        case .newTab:
            tabs.newTab()
            return "Opened a tab"
        case .open(let u):
            t.load(u)
            return "Opened \(Host.of(u) ?? u.absoluteString)"
        }
    }

    /// Starts a past prompt again in a fresh chat.
    func runAgain(_ prompt: String) async {
        await newChat()
        start(prompt)
    }

    func newChat(hands: Bool = false) async {
        await loop.newChat(hands: hands)
        tabs.beginChat()
    }

    // MARK: - Hands

    private func setHandsKey(_ record: String?) {
        let c = record.flatMap { try? JSONDecoder().decode(RunnerCredentials.self, from: Data($0.utf8)) }
        handsClient = c.map { RunnerClient(credentials: $0) }
        handsFingerprint = c.map { $0.tokenID.prefix(4) + " " + $0.tokenID.suffix(4) }
        hands.phone = handsClient
    }

    /// Asks Saarthi Hands for a key; the user allows it on the screen. Returns what went wrong.
    func pairHands() async -> String? {
        do {
            let c = try await RunnerClient(credentials: nil).pair(clientName: "Saarthi")
            let record = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
            guard Keychain.write(record, Keychain.hands) else { return "The Keychain refused the key. Unlock the phone and try again." }
            setHandsKey(record)
            return nil
        } catch { return error.localizedDescription }
    }

    func unpairHands() {
        _ = Keychain.write("", Keychain.hands)
        setHandsKey(nil)
    }

    private func startHands(_ text: String) -> Bool {
        guard settings.hasKey else { showSettings = true; return false }
        guard !loop.isActive, !routing, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard settings.handsAccepted, handsClient != nil else { showHands = true; return false }
        routing = true
        Task {
            let problem = await prepareHands()
            routing = false
            if let problem { loop.record(text, problem) } else { loop.send(text) }
        }
        return true
    }

    /// Everything a Hands task needs before it may start. Returns what is missing.
    private func prepareHands() async -> String? {
        guard await Questions.requestPermission() else { return "Hands needs notifications: that is where Saarthi asks you before a risky step. Allow them in the Settings app under Saarthi." }
        guard await Presence.allowed() else { return "Hands needs the microphone: it keeps Saarthi running while it works in another app. Nothing is recorded or sent. Allow it in the Settings app under Saarthi." }
        do { try presence.start() } catch { return "The microphone could not start, so Saarthi could not keep running in the background. End any call and try again." }
        permissions.answerWithin = 60
        return nil
    }

    func resume() {
        guard loop.chat.hands else { return loop.resume() }
        guard settings.handsAccepted, handsClient != nil else { showHands = true; return }
        Task { if let problem = await prepareHands() { loop.record("Resume", problem) } else { loop.resume() } }
    }

    private func handsEnded() {
        guard presence.isOn else { return }
        presence.stop()
        if !inFront { questions.tell(loop.lastError == nil ? "Saarthi is done" : "Saarthi stopped", loop.lastError ?? "Open Saarthi to read the answer.") }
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
        inFront = phase == .active
        if phase != .inactive { ask() }
        switch phase {
        case .background:
            tabs.save()
            // A Hands task works in other apps, so this one is always in the background then.
            guard loop.isActive, !loop.chat.hands else { return }
            loop.setBackground(true)
            // With a question open, that question is the notice.
            if settings.askInNotifications, permissions.card == nil { questions.tellWaiting() }
            backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBackgroundTask() }
        case .active:
            questions.clearWaiting()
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
    @ObservationIgnored private var debugServer: DebugServer?
    @ObservationIgnored private var evalRunning = false

    /// The arguments replace the launch arguments, so a task sees the same app either way.
    private func runEval(_ args: [String: Any]) {
        UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
        guard let id = args["evalTaskId"] as? String, let prompt = args["e2ePrompt"] as? String else { return }
        Self.applyLimits()
        permissions.mode = PermissionMode(rawValue: args["permissionMode"] as? String ?? "") ?? .ask
        // Read once at launch otherwise, so a task that comes later would not get the tool.
        settings.allowJavaScript = UserDefaults.standard.bool(forKey: "allowJavaScript") && args["allowJavaScript"] != nil
        evalRunning = true
        Task {
            await EvalRecorder(id: id, app: self).run(prompt)
            evalRunning = false
        }
    }

    /// Launch arguments for the automated runs: -startURL, -e2ePrompt.
    func runLaunchArguments() async {
        let d = UserDefaults.standard
        if d.bool(forKey: "startTask") { _ = try? await StartTaskIntent().perform() }
        if let port = Self.debugInt("debugPort"), let token = d.string(forKey: "debugToken"), token.count >= 16 {
            let server = DebugServer(token: token, state: { [unowned self] in evalRunning || loop.isActive ? "running" : "idle" },
                                     start: { [unowned self] in runEval($0) }, cancel: { [unowned self] in loop.stop() })
            do { try server.listen(on: UInt16(port)) } catch { print("debug server: \(error)") }
            debugServer = server
        }
        if d.string(forKey: "evalTaskId") == nil, let s = d.string(forKey: "startURL"), let u = AddressInput.webURL(s) { tabs.selected.load(u) }
        guard let prompt = d.string(forKey: "e2ePrompt") else { return }
        if let id = d.string(forKey: "evalTaskId") { return await EvalRecorder(id: id, app: self).run(prompt) }
        if permissions.mode != .auto { permissions.autoApproveHost = "127.0.0.1" }
        await newChat()
        start(prompt)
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
