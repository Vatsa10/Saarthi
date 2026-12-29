import XCTest
@testable import Saarthi

/// A small phone behind the fake runner: a Home Screen, Safari with a shop, and whatever a test puts on it.
final class PhoneScript: @unchecked Sendable {
    private let lock = NSLock()
    private var _app = "com.apple.springboard", _source = "", _alert: String?, _locked = false, _keyboard = false
    private var _onCall: (FakeRunner.Call, PhoneScript) -> FakeRunner.Answer? = { _, _ in nil }
    var app: String { get { lock.withLock { _app } } set { lock.withLock { _app = newValue } } }
    var source: String { get { lock.withLock { _source } } set { lock.withLock { _source = newValue } } }
    var alert: String? { get { lock.withLock { _alert } } set { lock.withLock { _alert = newValue } } }
    var locked: Bool { get { lock.withLock { _locked } } set { lock.withLock { _locked = newValue } } }
    var keyboard: Bool { get { lock.withLock { _keyboard } } set { lock.withLock { _keyboard = newValue } } }
    var onCall: (FakeRunner.Call, PhoneScript) -> FakeRunner.Answer? { get { lock.withLock { _onCall } } set { lock.withLock { _onCall = newValue } } }

    /// Elements in one column, 60 points apart.
    func show(_ elements: [(kind: String, label: String)], from top: Int = 100) {
        source = "Application, label: 'App', {{0, 0}, {400, 800}}\n" + elements.enumerated().map { i, e in
            "  \(e.kind), label: '\(e.label)', {{20, \(top + i * 60)}, {360, 40}}"
        }.joined(separator: "\n")
    }

    func answer(_ c: FakeRunner.Call) -> FakeRunner.Answer {
        if let a = onCall(c, self) { return a }
        switch c.method {
        case "is_locked": return .result(["locked": .bool(locked)])
        case "page_source":
            var r: [String: JSONValue] = ["source": .string(source), "bundle_id": .string(app), "keyboard": ["visible": .bool(keyboard)]]
            if let alert { r["system_alert"] = true; r["system_alert_title"] = .string(alert) }
            return .result(r)
        case "screenshot": return .result(["data": "aGk="])
        case "launch_app": app = c.params["bundle_id"]?.string ?? ""; return .result([:])
        case "home": app = "com.apple.springboard"; return .result([:])
        default: return .result([:])
        }
    }
}

@MainActor
final class HandsTests: XCTestCase {
    private let safari = "com.apple.mobilesafari"
    private var phone: PhoneScript!
    private var runner: FakeRunner!
    private var permissions: PermissionManager!
    private var apps: HandsApps!
    private var hands: HandsExecutor!
    private let reads: Set<String> = ["is_locked", "page_source", "screenshot", "device_info"]
    /// What was done to the phone, without the looks.
    private var touches: [String] { runner.calls.map(\.method).filter { !reads.contains($0) } }

    override func setUp() async throws {
        phone = PhoneScript()
        phone.show([("Icon", "Safari")])
        let script = phone!
        runner = try await FakeRunner { script.answer($0) }
        permissions = PermissionManager(mode: .auto, defaults: freshDefaults())
        apps = HandsApps(defaults: freshDefaults())
        hands = HandsExecutor(permissions: permissions, apps: apps)
        hands.phone = runner.client()
        hands.pace = 0.01
        hands.beginTask()
    }
    override func tearDown() async throws { runner.stop() }

    private func reply(_ calls: (String, JSONValue)...) async throws -> [ToolResult] {
        hands.beginReply()
        var out: [ToolResult] = []
        for (i, c) in calls.enumerated() { out.append(try await hands.run(ToolCall(id: "t\(i)", name: c.0, input: c.1))) }
        return out
    }
    private func run(_ name: String, _ input: JSONValue = [:]) async throws -> ToolResult { try await reply((name, input))[0] }
    private func inSafari(_ elements: [(kind: String, label: String)]) async throws {
        phone.app = safari
        phone.show(elements)
        _ = try await run("phone_look")
    }
    private func stops(_ code: Int, line: UInt = #line, _ body: () async throws -> Void) async {
        do { try await body(); XCTFail("did not stop", line: line) }
        catch let s as TaskStop { XCTAssertEqual(s.fault.code, code, line: line) }
        catch { XCTFail("\(error)", line: line) }
    }

    // MARK: - The recorded screens

    private func recorded(_ name: String) throws -> Screen {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "fixtures/hands/\(name)-page_source", withExtension: "json"))
        let v = try JSONValue.parse(Data(contentsOf: url))
        let nodes = PageSource.parse(v["source"]?.string ?? "")
        return Screen(width: 440, height: 956, elements: ElementList.elements(from: nodes, screen: Frame(x: 0, y: 0, width: 440, height: 956)), app: v["bundle_id"]?.string ?? "")
    }

    func testElementListOfRecordedScreens() throws {
        let calculator = try recorded("calculator")
        XCTAssertEqual(calculator.elements.count, 53)
        XCTAssertEqual(calculator.elements.last?.label, ElementList.unlistedKeyLabel)
        XCTAssertEqual(calculator.elements.first { $0.label == "8" }?.centerX, 168)
        XCTAssertTrue(calculator.isOnKeypad(x: 168, y: 702))
        let settings = try recorded("settings")
        XCTAssertEqual(settings.app, "com.apple.Preferences")
        XCTAssertEqual(settings.elements.first { $0.identifier == "com.apple.settings.airplaneMode" }?.label, "Airplane Mode (off)")
        XCTAssertFalse(settings.elements.contains { $0.kind == "Image" || $0.label == "Wi-Fi" })
        let clock = try recorded("clock")
        XCTAssertEqual(clock.elements.prefix(3).map(\.label), ["Alarms", "Edit", "Add"])
        for s in [calculator, settings, clock] {
            XCTAssertEqual(s.elements.map(\.index), Array(1...s.elements.count))
            XCTAssertTrue(s.elements.allSatisfy { !$0.name.isEmpty && $0.x >= 0 && $0.y + $0.height <= 956 })
        }
    }

    // MARK: - Apps

    func testAppsThatCanNeverBeAdded() {
        for (name, id) in [("Wallet", "com.apple.Passbook"), ("Passwords", "com.apple.Passwords"), ("Settings", "com.apple.Preferences"), ("App Store", "com.apple.AppStore"),
                           ("Google Authenticator", "com.google.Authenticator"), ("Google Pay", "com.google.paisa.user"), ("PhonePe", "com.phonepe.PhonePeApp"), ("Paytm", "net.one97.paytm"),
                           ("BHIM", "in.org.npci.upiapp"), ("CRED", "com.dreamplug.credapp"), ("YONO SBI", "com.sbi.yono"), ("HDFC Bank", "com.hdfcbank.x"), ("iMobile", "com.icicibank.imobile"),
                           ("Groww", "com.nextbillion.groww"), ("Bitwarden", "com.x.bitwarden.passwordmanager"), ("मेरा बैंक", "com.x.y"), ("Saarthi", Bundle.main.bundleIdentifier ?? ""),
                           ("Hands", "com.me.saarthi.ictrl.uitests.xctrunner"), ("Nothing", "")] {
            XCTAssertTrue(HandsApps.never(HandsApp(name: name, id: id)), name)
            XCTAssertFalse(apps.add(HandsApp(name: name, id: id)), name)
        }
        for (name, id) in [("Safari", safari), ("Chrome", "com.google.chrome.ios"), ("Notes", "com.apple.mobilenotes"), ("Maps", "com.apple.Maps"), ("Zomato", "com.zomato.zomato"), ("WhatsApp", "net.whatsapp.WhatsApp")] {
            XCTAssertFalse(HandsApps.never(HandsApp(name: name, id: id)), name)
        }
        XCTAssertEqual(apps.list, HandsApps.standard)
    }

    func testAForbiddenAppInTheStoredListIsStillRefused() async throws {
        let d = freshDefaults()
        d.set(try JSONEncoder().encode([HandsApp(name: "Wallet", id: "com.apple.Passbook")]), forKey: "handsApps")
        XCTAssertFalse(HandsApps(defaults: d).allows("com.apple.Passbook"))
        XCTAssertNil(HandsApps(defaults: d).named("Wallet"))
    }

    func testAnotherAppInFrontStopsEverything() async throws {
        try await inSafari([("Button", "Directions")])
        phone.app = "com.apple.Maps"
        for c: (String, JSONValue) in [("phone_look", [:]), ("phone_tap", ["n": 1]), ("phone_swipe", ["direction": "up"]), ("phone_home", [:]), ("phone_open_app", ["name": "Safari"])] {
            await stops(50) { _ = try await self.reply(c) }
        }
        XCTAssertEqual(touches, [])
        XCTAssertFalse(runner.calls.contains { $0.method == "screenshot" })
    }

    func testATapThatOpensAnotherAppStopsTheTask() async throws {
        try await inSafari([("Button", "Directions")])
        phone.onCall = { c, p in if c.method == "tap" { p.app = "com.apple.Maps" }; return nil }
        await stops(50) { _ = try await self.run("phone_tap", ["n": 1]) }
    }

    func testTheHomeScreenIsNotReadOrTouched() async throws {
        phone.show([("Icon", "Private Diary")])
        let r = try await run("phone_look", ["image": true])
        XCTAssertFalse(r.text.contains("Diary"))
        XCTAssertEqual(r.content.count, 1)
        let t = try await run("phone_tap", ["x": 100, "y": 100])
        XCTAssertTrue(t.isError)
        let o = try await run("phone_open_app", ["name": "Wallet"])
        XCTAssertTrue(o.isError)
        XCTAssertEqual(touches, [])
    }

    func testLockAndSystemAlertStopTheTask() async throws {
        try await inSafari([("Button", "Next")])
        phone.alert = "Allow Safari to use your location?"
        await stops(52) { _ = try await self.run("phone_tap", ["n": 1]) }
        phone.alert = nil
        phone.locked = true
        await stops(51) { _ = try await self.run("phone_tap", ["n": 1]) }
        XCTAssertEqual(touches, [])
    }

    // MARK: - Secret places

    func testSecretFieldsAreNeverTypedInto() async throws {
        try await inSafari([("TextField", "Email"), ("SecureTextField", "Password")])
        let tap = try await run("phone_tap", ["n": 2])
        XCTAssertTrue(tap.text.contains("refused"))
        // Even with the focus in another field, because the page can move it.
        let r = try await reply(("phone_tap", ["n": 1]), ("phone_type", ["text": "x"]))
        XCTAssertTrue(r[1].text.contains("refused"), r[1].text)
        phone.keyboard = true
        _ = try await run("phone_look")
        let byPoint = try await run("phone_tap", ["x": 200, "y": 700])
        XCTAssertTrue(byPoint.text.contains("refused"))
        XCTAssertEqual(touches, ["tap"])
        for l in ["One-time code", "OTP", "CVV", "Card number", "UPI PIN", "Verification code", "पासवर्ड"] {
            XCTAssertTrue(HandsExecutor.isSecret(ScreenElement(index: 1, kind: "TextField", label: l, x: 0, y: 0, width: 9, height: 9)), l)
        }
        for l in ["Search", "Address", "PIN code", "Name", "Shopping"] {
            XCTAssertFalse(HandsExecutor.isSecret(ScreenElement(index: 1, kind: "TextField", label: l, x: 0, y: 0, width: 9, height: 9)), l)
        }
    }

    func testHumanChecksAreNotTouched() async throws {
        try await inSafari([("Switch", "I'm not a robot")])
        let r = try await run("phone_tap", ["n": 1])
        XCTAssertTrue(r.text.contains("check for humans"))
        XCTAssertEqual(touches, [])
    }

    // MARK: - Risk

    private func whenAsked(_ a: Answer?, _ then: @escaping () -> Void = {}) {
        permissions.onCard = { [unowned self] open in
            guard open else { return }
            then()
            if let a { Task { self.permissions.answer(a) } }
        }
    }

    func testRiskyTapsAreAskedEveryTimeInAuto() async throws {
        try await inSafari([("Button", "Pay ₹499"), ("Button", "Back")])
        whenAsked(.deny)
        let no = try await run("phone_tap", ["n": 1])
        XCTAssertTrue(no.text.contains("denied"))
        XCTAssertEqual(touches, [])
        whenAsked(.approve)
        _ = try await run("phone_tap", ["n": 1])
        _ = try await run("phone_tap", ["n": 1])
        XCTAssertEqual(permissions.cardsShown, 3)
        XCTAssertEqual(touches, ["tap", "tap"])
    }

    func testNoAnswerIsANo() async throws {
        try await inSafari([("Button", "Delete")])
        permissions.answerWithin = 0.2
        let r = try await run("phone_tap", ["n": 1])
        XCTAssertTrue(r.text.contains("counts as no"), r.text)
        XCTAssertEqual(touches, [])
    }

    func testAnApprovalIsForTheSameControlOnly() async throws {
        try await inSafari([("Button", "Send")])
        whenAsked(.approve) { self.phone.show([("Button", "Delete account")]) }
        let r = try await run("phone_tap", ["n": 1])
        XCTAssertTrue(r.text.hasPrefix("not run"), r.text)
        XCTAssertEqual(touches, [])
    }

    func testAPointWithoutANameAndTextInsideAButton() async throws {
        phone.app = safari
        phone.source = """
        Application, {{0, 0}, {400, 800}}
          Button, label: 'Place order', {{20, 600}, {360, 60}}
            StaticText, label: '₹499', {{150, 615}, {80, 30}}
          Button, id: 'sendButton', {{20, 700}, {60, 60}}
        """
        _ = try await run("phone_look")
        whenAsked(.deny)
        for i: JSONValue in [["n": 2], ["n": 3], ["x": 190, "y": 630], ["x": 200, "y": 300]] { _ = try await run("phone_tap", i) }
        XCTAssertEqual(permissions.cardsShown, 4)
        XCTAssertEqual(touches, [])
    }

    func testTheSecondOpinionOnlyAddsQuestions() async throws {
        let d = FakeDecisions()
        hands.decisions = d
        try await inSafari([("Button", "भुगतान करें"), ("Button", "Buy now")])
        whenAsked(.deny)
        d.answers["click"] = Decision(choice: "purchase", agreed: true)
        _ = try await run("phone_tap", ["n": 1])
        d.answers["click"] = Decision(choice: "none", agreed: true)
        _ = try await run("phone_tap", ["n": 2])
        XCTAssertEqual(permissions.cardsShown, 2)
        XCTAssertEqual(touches, [])
    }

    func testReturnInAMessageBoxIsAsked() async throws {
        try await inSafari([("TextView", "Message")])
        whenAsked(.deny)
        let r = try await reply(("phone_tap", ["n": 1]), ("phone_type", ["text": "Hello", "submit": true]))
        XCTAssertTrue(r[1].isError)
        XCTAssertTrue(r[1].text.contains("alone"), r[1].text)
        let again = try await run("phone_type", ["text": "", "submit": true])
        XCTAssertTrue(again.text.contains("denied"), again.text)
        XCTAssertEqual(runner.calls.filter { $0.params["submit"]?.bool == true }.count, 0)
    }

    // MARK: - Trust

    func testWhatStillRunsInOneReply() async throws {
        try await inSafari([("TextField", "Address"), ("Button", "Next"), ("Button", "Other")])
        let r = try await reply(("phone_tap", ["n": 1]), ("phone_type", ["text": "example.com"]), ("phone_tap", ["n": 2]), ("phone_tap", ["n": 3]))
        XCTAssertEqual(r.map(\.isError), [false, false, true, true])
        XCTAssertTrue(r[2].text.hasPrefix("not run"))
        XCTAssertEqual(touches, ["tap", "type"])
        XCTAssertEqual(ScreenTrust.after(tapAtX: 200, y: 180, on: try recorded("settings"), from: .asSeen), .unknown)
        XCTAssertEqual(ScreenTrust.after(tapAtX: 168, y: 702, on: try recorded("calculator"), from: .asSeen), .asSeen)
    }

    func testAControlThatMovedIsNotTapped() async throws {
        try await inSafari([("Button", "First"), ("Button", "Second")])
        phone.show([("Button", "Advert"), ("Button", "First"), ("Button", "Second")])
        let r = try await run("phone_tap", ["n": 1])
        XCTAssertTrue(r.text.hasPrefix("not run"))
        XCTAssertEqual(touches, [])
    }

    func testTypingNeedsAFieldTappedFirst() async throws {
        try await inSafari([("TextField", "Address")])
        let r = try await run("phone_type", ["text": "x"])
        XCTAssertTrue(r.text.contains("tap the text field first"))
        XCTAssertEqual(touches, [])
    }

    func testNothingIsSentTwiceAfterATimeout() async throws {
        try await inSafari([("Button", "Next")])
        phone.onCall = { c, _ in c.method == "tap" ? .http(status: 200, body: "garbled") : nil }
        let r = try await run("phone_tap", ["n": 1])
        XCTAssertTrue(r.text.contains("Do not repeat it"), r.text)
        XCTAssertEqual(touches, ["tap"])
        let next = try await run("phone_tap", ["n": 1])
        XCTAssertTrue(next.isError)
        XCTAssertEqual(touches, ["tap"])
        let silent = try await FakeRunner { _ in .silence }
        do { _ = try await silent.client().call("tap", timeout: 0.5); XCTFail("answered") } catch { XCTAssertEqual(error as? RunnerError, .timeout(method: "tap", seconds: 0.5)) }
        XCTAssertEqual(silent.calls.count, 1)
        silent.stop()
    }

    func testPairingGivesAKeyThatWorks() async throws {
        let key = FakeRunner.key.hexString, script = phone!
        let r = try await FakeRunner(pairing: { _ in (200, #"{"token":"\#(key)","client_name":"Saarthi"}"#) }, answer: { script.answer($0) })
        defer { r.stop() }
        let client = RunnerClient(port: r.port, credentials: nil)
        do { _ = try await client.locked(); XCTFail("worked without a key") } catch { XCTAssertEqual(error as? RunnerError, .notPaired) }
        let c = try await client.pair(clientName: "Saarthi")
        XCTAssertEqual(c, try JSONDecoder().decode(RunnerCredentials.self, from: JSONEncoder().encode(c)))
        let locked = try await client.locked()
        XCTAssertFalse(locked)
    }

    // MARK: - A whole task

    /// A scripted model opens Safari, looks, taps, types, submits, and is refused one purchase.
    func testAWholeTaskThroughTheLoop() async throws {
        let field = "com.apple.mobilesafari", script = phone!
        script.onCall = { c, p in
            switch c.method {
            case "launch_app": p.app = field; p.show([("TextField", "Address"), ("Button", "Share")]); return .result([:])
            case "type" where c.params["submit"]?.bool == true: p.show([("StaticText", "Lamp ₹499"), ("Button", "Buy now"), ("Link", "Reviews")]); return .result([:])
            default: return nil
            }
        }
        StubProtocol.reset([
            SSE.message([SSE.thinking, SSE.tool("a", "phone_open_app", ["name": "Safari"])], stop: "tool_use"),
            SSE.message([SSE.tool("b", "phone_look", ["image": true])], stop: "tool_use"),
            SSE.message([SSE.tool("c", "phone_tap", ["n": 1]), SSE.tool("d", "phone_type", ["text": "shop.test", "submit": true])], stop: "tool_use"),
            SSE.message([SSE.tool("e", "phone_tap", ["n": 2])], stop: "tool_use"),
            SSE.message([SSE.text("The lamp costs ₹499. I did not buy it.")], stop: "end_turn")
        ])
        let dir = FileManager.default.temporaryDirectory.appending(path: "hands-\(UUID())")
        let store = ChatStore(url: dir.appending(path: "chat.json"))
        let client = AnthropicClient(protocolClasses: [StubProtocol.self], sleep: { _ in }) { .init(baseURL: URL(string: "https://api.test")!, apiKey: "k") }
        let browser = FakeTools()
        var loop: AgentLoop!
        loop = AgentLoop(client: client, tools: ToolRouter(browser: browser, hands: hands) { loop.chat.hands }, permissions: permissions, store: store, runs: RunStore(folder: dir.appending(path: "runs")),
                         config: .init(model: { "m" }, tokenBudget: { 0 }, javascript: { true }, context: { HandsPrompt.context(mode: .auto, apps: HandsApps.standard, todo: $0.todo, notes: $0.notes) }))
        await loop.newChat(hands: true)
        whenAsked(.deny)
        loop.send("What does the lamp cost?")
        await loop.finished()
        XCTAssertNil(loop.lastError)
        XCTAssertEqual(loop.chat.items.last?.text, "The lamp costs ₹499. I did not buy it.")
        XCTAssertEqual(touches, ["launch_app", "tap", "type", "type"])
        XCTAssertEqual(permissions.cardsShown, 1)
        XCTAssertTrue(browser.calls.isEmpty)
        let names = StubProtocol.requests[0]["tools"]?.array?.compactMap { $0["name"]?.string } ?? []
        XCTAssertTrue(names.contains("phone_tap") && !names.contains("navigate") && !names.contains("javascript_tool"), "\(names)")
        XCTAssertTrue(StubProtocol.requests[0]["system"]?.text.contains("real apps") == true)
        XCTAssertNil(loop.chat.conversation.problem)
        XCTAssertEqual(store.load()?.hands, true)

        // An app that is not allowed ends the task and says so.
        phone.app = "com.apple.Maps"
        StubProtocol.reset([SSE.message([SSE.tool("f", "phone_look")], stop: "tool_use")])
        loop.send("go on")
        await loop.finished()
        XCTAssertTrue(loop.lastError?.contains("com.apple.Maps") == true, loop.lastError ?? "")
        XCTAssertNil(loop.chat.conversation.problem)

        // Stop wins while a question is open.
        phone.app = safari
        permissions.onCard = { _ in }
        StubProtocol.reset([SSE.message([SSE.tool("g", "phone_look")], stop: "tool_use"), SSE.message([SSE.tool("h", "phone_tap", ["n": 2])], stop: "tool_use")])
        loop.send("buy it")
        try await eventually("card") { self.permissions.card != nil }
        loop.stop()
        await loop.finished()
        XCTAssertEqual(touches.count, 4)
        XCTAssertEqual(loop.state, .idle)
    }
}
