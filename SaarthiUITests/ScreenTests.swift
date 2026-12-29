import XCTest

/// Drives the real screens against an in-process mock and attaches a screenshot of each.
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!
    private var api: MockAPI!

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ script: [MockAPI.Reply] = [], mode: String = "ask", _ extra: [String] = []) throws {
        api = try MockAPI(script)
        app = XCUIApplication()
        app.launchArguments = ["-apiBaseURL", api.base, "-permissionMode", mode, "-autoConfirmed", "NO"] + extra
        app.launch()
        if app.buttons["Discard"].waitForExistence(timeout: 1) { app.buttons["Discard"].tap() }
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    private func send(_ text: String) {
        let f = app.descendants(matching: .any)["Message"].firstMatch
        XCTAssertTrue(f.waitForExistence(timeout: 5))
        f.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { f.tap(); wait(app.keyboards.firstMatch) }
        f.typeText(text)
        app.buttons["Send"].tap()
    }
    private func wait(_ e: XCUIElement, _ t: Double = 10, line: UInt = #line) { XCTAssertTrue(e.waitForExistence(timeout: t), "\(e)", line: line) }
    private func text(_ s: String) -> XCUIElement { app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }

    func testPanelAndAutoConfirmation() throws {
        try launch()
        wait(app.buttons["Speak"])
        shot("panel-collapsed")
        app.buttons["Expand chat"].tap()
        wait(app.buttons["New chat"])
        app.buttons["New chat"].tap()
        shot("panel-expanded-empty")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Ask before acting'")).firstMatch.tap()
        wait(app.buttons["Auto"])
        shot("mode-menu")
        app.buttons["Auto"].tap()
        wait(app.alerts["Turn on Auto?"])
        shot("auto-confirmation")
        app.alerts.buttons["Cancel"].tap()
        wait(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Ask before acting'")).firstMatch)
    }

    func testSettings() throws {
        try launch()
        app.buttons["Settings"].tap()
        wait(app.navigationBars["Settings"])
        shot("settings-top")
        app.swipeUp()
        shot("settings-bottom")
        app.swipeDown()
        let ask = app.switches["Ask in notifications"].firstMatch
        wait(ask)
        if ask.value as? String == "0" { ask.switches.firstMatch.exists ? ask.switches.firstMatch.tap() : ask.tap() }
        // iOS asks only the first time.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let on = NSPredicate(format: "value == '1'")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: on, evaluatedWith: ask)], timeout: 5), .completed)
        app.buttons["Done"].tap()
        wait(app.buttons["Settings"])
    }

    /// The costs come first, then pairing and the list of apps. A payment app is refused by its name alone.
    func testHands() throws {
        try launch([], mode: "ask", ["-handsAccepted", "NO"])
        app.buttons["Expand chat"].tap()
        wait(app.buttons["New Hands chat"])
        app.buttons["New Hands chat"].tap()
        wait(text("This chat works in Safari and Chrome"))
        shot("hands-chat-empty")
        send("Open Safari")
        wait(app.navigationBars["Hands"])
        shot("hands-costs")
        app.swipeUp()
        wait(app.buttons["I understand, set up Hands"])
        app.buttons["I understand, set up Hands"].tap()
        wait(text("com.apple.mobilesafari"))
        shot("hands-setup")
        let name = app.textFields["Name of another app"]
        if !name.isHittable { app.swipeUp() }
        name.tap()
        name.typeText("Paytm")
        app.buttons["Find"].tap()
        wait(text("Paytm can never be used with Hands."))
        shot("hands-refused-app")
        app.buttons["Done"].tap()
        // The message was not taken, so it is still in the field.
        wait(app.buttons["Send"])
        app.buttons["New chat"].tap()
    }

    func testPlanSiteCardAndFinishedPanel() throws {
        try launch([
            ("update_plan", ["domains": ["127.0.0.1", "example.com"], "approach": ["Open the shop page", "Read the prices of the three cheapest trains", "Compare them and report back"]], ""),
            ("todo_write", ["items": [["id": "1", "text": "Open the form page", "status": "in_progress"], ["id": "2", "text": "Report the heading", "status": "pending"]]], ""),
            ("tabs_context", [:], ""),
            ("note_save", ["title": "Heading", "content": "The heading is Edit profile"], ""),
            ("todo_write", ["items": [["id": "1", "text": "Open the form page", "status": "done"], ["id": "2", "text": "Report the heading", "status": "done"]]], ""),
            (nil, [:], "The page heading is **Edit profile**.")
        ], mode: "plan")
        send("Read the form page")
        wait(app.buttons["Reject"])
        shot("plan-card")
        app.buttons["Approve"].tap()
        wait(text("Tasks 2 of 2"), 20)
        shot("panel-finished")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Notes (1)'")).firstMatch.tap()
        shot("panel-notes-open")
        app.buttons["Task history"].tap()
        wait(app.navigationBars["Task history"])
        shot("history")
        app.cells.firstMatch.tap()
        wait(app.buttons["Run again"])
        shot("history-detail")
    }

    func testSiteAndRiskCards() throws {
        try launch(mode: "ask")
        api.set([("navigate", ["url": api.base + "/fixtures/tickets-hi.html"], ""), ("read_page", [:], ""), ("computer", ["action": "left_click", "ref": "ref_1"], "")])
        send("Pay for the tickets")
        wait(app.buttons["Allow once"])
        shot("site-card")
        app.buttons["Allow once"].tap()
        wait(app.buttons["Deny"], 15)
        wait(app.buttons["Approve"])
        shot("risk-card")
        app.buttons["Deny"].tap()
        wait(text("All done."), 15)
        XCTAssertFalse(app.webViews.staticTexts["PAYMENT DONE"].exists)
    }

    /// The number goes in after the card; the user types the code on the page, and the task goes on without another tap.
    func testNumberCardAndCode() throws {
        try launch([], mode: "auto", ["-autoConfirmed", "YES"])
        api.set([("navigate", ["url": api.base + "/signin.html"], ""), ("read_page", [:], ""),
                 ("fill_phone", ["ref": "ref_1"], ""), ("computer", ["action": "left_click", "ref": "ref_3"], ""), ("read_page", [:], ""),
                 ("wait_for_code", ["ref": "ref_4"], ""), ("get_page_text", [:], ""), (nil, [:], "Signed in.")])
        send("Sign in with my number")
        wait(text("Give your number to"), 20)
        let field = app.textFields["Mobile number"].firstMatch
        wait(field)
        field.tap()
        if let old = field.value as? String, old.allSatisfy(\.isNumber) { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        field.typeText("9876543210")
        shot("phone-card")
        app.buttons["Fill in"].tap()
        // Pressing the button that sends the code may ask first.
        if app.buttons["Approve"].waitForExistence(timeout: 4) { app.buttons["Approve"].tap() }
        wait(text("Enter the code from"), 20)
        shot("code-card")
        let digits = app.webViews.textFields.matching(NSPredicate(format: "label == 'Digit'"))
        wait(digits.firstMatch)
        for i in 0..<4 {
            digits.element(boundBy: i).tap()
            if i == 0 { wait(app.keyboards.firstMatch); shot("code-card-keyboard") }
            digits.element(boundBy: i).typeText(String(i + 1))
        }
        wait(text("Signed in."), 20)
        shot("code-entered")
    }

    func testTokenBudgetPauses() throws {
        try launch([("tabs_context", [:], ""), ("tabs_context", ["x": 1], "")], mode: "auto", ["-tokenBudget", "50"])
        send("Go")
        wait(app.buttons["Continue"])
        shot("budget-card")
        app.buttons["Stop"].firstMatch.tap()
        wait(app.buttons["Speak"])
    }

    func testBackgroundPauseAndReturn() throws {
        try launch([("tabs_context", [:], "")], mode: "auto")
        api.delay = 3
        send("Go")
        wait(app.buttons["Stop"])
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        wait(text("Paused while the app was in the background"))
        shot("after-background")
        wait(text("All done."), 20)
    }

    func testResumeBannerAfterTheAppIsKilled() throws {
        try launch([("tabs_context", [:], "")], mode: "auto")
        api.delay = 20
        send("A long task")
        wait(app.buttons["Stop"])
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        api.delay = 0
        app.launch()
        wait(app.buttons["Resume"])
        shot("resume-banner")
        app.buttons["Resume"].tap()
        wait(text("All done."), 20)
    }

    /// The path that Control Center and the Action button use.
    func testStartIntentOpensTheKeyboard() throws {
        try launch([], mode: "ask", ["-startTask", "YES"])
        wait(app.buttons["New chat"])
        wait(app.keyboards.firstMatch)
        shot("start-intent")
    }
}
