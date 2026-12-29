import Foundation

/// Ends the task at once: something happened that only the user may deal with.
struct TaskStop: Error { var fault: Fault }

/// Runs the tool calls of a Hands chat on the phone. Every action starts with a fresh look, and all safety checks are made on that look.
@MainActor
final class HandsExecutor: ToolRunning {
    let permissions: PermissionManager
    let apps: HandsApps
    /// Nil until paired.
    var phone: Phone?
    /// Only adds caution.
    var decisions: DecisionModel?
    var onStatus: (String) -> Void = { _ in }
    /// Seconds between two looks while the screen settles.
    var pace = 0.3

    /// The screen of the newest list given to the model, and the one it wrote this reply from.
    private var seen: Screen?
    private var shown: Screen?
    private var trust = ScreenTrust.unknown
    /// The text field this agent tapped last. Typing goes there and nowhere else.
    private var field: ScreenElement?
    /// A call of this reply was refused or failed; the rest must not run.
    private var halted = false
    private var acted = false
    private var opinions: [String: String] = [:]

    init(permissions: PermissionManager, apps: HandsApps) {
        self.permissions = permissions
        self.apps = apps
    }

    private struct ToolError: Error { var message: String }

    func beginTask() { seen = nil; field = nil; opinions = [:] }

    func beginReply() {
        shown = seen
        trust = seen == nil ? (field == nil ? .unknown : .focusOnly) : .asSeen
        halted = false
        acted = false
    }

    static func looks(_ tool: String) -> Bool { tool == "phone_look" || tool == "phone_wait" }

    func run(_ call: ToolCall) async throws -> ToolResult {
        var r = ToolResult(id: call.id, content: [], stub: "[earlier \(call.name) removed]")
        guard Self.looks(call.name) || !halted && trust.permits(call.name) else {
            halted = true
            r.isError = true
            r.content = [.text("not run: the screen changed, look again")]
            return r
        }
        do {
            r.content = try await perform(call)
        } catch let e as ToolError {
            r.isError = true
            r.content = [.text(e.message)]
        } catch let e as RunnerError {
            r.isError = true
            r.content = [.text(try message(e, Self.looks(call.name)))]
        }
        try Task.checkCancellation()
        if !Self.looks(call.name) {
            acted = true
            if r.isError { halted = true }
        }
        return r
    }

    /// Nothing is ever sent twice: a call without an answer may still have been carried out.
    private func message(_ e: RunnerError, _ looking: Bool) throws -> String {
        switch e {
        case .notPaired, .unauthorized: throw TaskStop(fault: .handsPairing(e.localizedDescription))
        case .unreachable: throw TaskStop(fault: .handsRunner(e.localizedDescription))
        case .timeout where !looking, .invalidResponse where !looking:
            seen = nil
            field = nil
            return "\(e.localizedDescription) It is unknown whether the action happened. Do not repeat it; look at the screen to find out"
        default: return e.localizedDescription
        }
    }

    // MARK: - Looking

    private func theName(_ id: String) -> String { apps.app(id)?.name ?? (id.isEmpty ? "an unknown app" : id) }
    /// The Home Screen and Saarthi itself: nothing there is read or touched, but an app may be opened from them.
    private func isNeutral(_ s: Screen) -> Bool { s.app == "com.apple.springboard" || s.app == Bundle.main.bundleIdentifier }

    /// A look that is safe to use. The task ends if the phone is locked, a system alert is up or another app is in front.
    private func look() async throws -> Screen {
        guard let phone else { throw TaskStop(fault: .handsPairing(RunnerError.notPaired.localizedDescription)) }
        try Task.checkCancellation()
        if try await phone.locked() { throw TaskStop(fault: .handsLocked) }
        let s = try await phone.look()
        if let alert = s.alert { throw TaskStop(fault: .handsAlert(alert)) }
        guard isNeutral(s) || apps.allows(s.app) else { throw TaskStop(fault: .handsApp(theName(s.app))) }
        try Task.checkCancellation()
        return s
    }

    private func lookInApp() async throws -> Screen {
        let s = try await look()
        guard !isNeutral(s) else { throw ToolError(message: "no app is open. Open one with phone_open_app: \(names)") }
        return s
    }

    private var names: String { apps.list.filter { !HandsApps.never($0) }.map(\.name).joined(separator: ", ") }

    /// Waits until two looks in a row list the same elements.
    private func settled(for seconds: Double = 4) async throws -> Screen {
        let end = Date().addingTimeInterval(seconds)
        var last = try await look()
        while Date() < end {
            try await Task.sleep(nanoseconds: UInt64(pace * 1_000_000_000))
            let next = try await look()
            if next.elements == last.elements, next.app == last.app { return next }
            last = next
        }
        return last
    }

    /// The list the model reads. Neutral screens are not described.
    func text(_ s: Screen, limit: Int = 12_000) -> String {
        if isNeutral(s) { return "front: \(s.app == Bundle.main.bundleIdentifier ? "Saarthi" : "Home Screen"). Open an app with phone_open_app: \(names)" }
        var out = "app: \(theName(s.app)), screen \(Int(s.width))x\(Int(s.height)), keyboard \(s.keyboard ? "up" : "down")"
        for e in s.elements {
            let name = e.label.isEmpty ? "(id \(e.identifier.prefix(60)))" : "\"\(e.label.prefix(200))\""
            let line = "\n\(e.index) \(e.kind) \(name) at \(Int(e.centerX)),\(Int(e.centerY))"
            guard out.count + line.count < limit else { return out + "\n(cut; phone_look lists the rest)" }
            out += line
        }
        return out + (s.elements.isEmpty ? "\nno elements; use phone_look with image true" : "")
    }

    // MARK: - Tools

    private func perform(_ call: ToolCall) async throws -> [Block] {
        let i = call.input
        switch call.name {
        case "phone_look":
            onStatus("Looking at the screen")
            let s = try await look()
            var out: [Block] = [.text(text(s, limit: 20_000))]
            if i["image"]?.bool == true, !isNeutral(s) {
                let picture = try await phone?.picture() ?? ""
                // The picture was taken between two looks that both showed an allowed app.
                guard try await look().app == s.app else { throw ToolError(message: "the app in front changed; look again") }
                out.append(.image(base64: picture))
            }
            seen = isNeutral(s) ? nil : s
            return out
        case "phone_wait":
            let n = min(max(i["seconds"]?.double ?? 2, 0), 10)
            onStatus("Waiting")
            try await Task.sleep(nanoseconds: UInt64(n * 1_000_000_000))
            return [.text("waited \(n) seconds")]
        case "phone_open_app": return try await open(i["name"]?.string ?? "")
        case "phone_home":
            onStatus("Going to the Home Screen")
            _ = try await look()
            forget()
            try await phone?.home()
            return [.text("pressed Home")]
        case "phone_tap": return try await tap(i)
        case "phone_type": return try await type(i["text"]?.string ?? "", submit: i["submit"]?.bool ?? false)
        case "phone_swipe":
            guard let d = SwipeDirection(rawValue: i["direction"]?.string ?? "") else { throw ToolError(message: "direction must be up, down, left or right") }
            onStatus("Swiping \(d.rawValue)")
            let s = try await lookInApp()
            field = nil
            trust = .unknown
            seen = nil
            try await phone?.swipe(d, in: s)
            return try await receipt("swiped \(d.rawValue)", before: s)
        default: throw ToolError(message: "unknown tool \(call.name)")
        }
    }

    private func forget() { seen = nil; field = nil; trust = .unknown }

    /// What was done, and the new list so that the model can act again at once.
    private func receipt(_ done: String, before: Screen, brief: Bool = false) async throws -> [Block] {
        let now = try await settled()
        seen = isNeutral(now) ? nil : now
        if now.elements == before.elements, now.app == before.app { return [.text("\(done); nothing visible changed")] }
        return [.text("\(done)\n\(text(now, limit: brief ? 2_000 : 8_000))")]
    }

    private func open(_ name: String) async throws -> [Block] {
        guard let app = apps.named(name) else { throw ToolError(message: "\(name.isEmpty ? "that app" : name) is not on the user's list. Allowed: \(names). Only the user can add an app, in Settings") }
        onStatus("Opening \(app.name)")
        _ = try await look()
        forget()
        try await phone?.launch(app.id)
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            let s = try await look()
            if s.app == app.id {
                let now = try await settled()
                seen = isNeutral(now) ? nil : now
                return [.text("opened \(app.name)\n\(text(now, limit: 8_000))")]
            }
            try await Task.sleep(nanoseconds: UInt64(pace * 1_000_000_000))
        }
        throw ToolError(message: "\(app.name) did not come to the front. It may not be installed")
    }

    /// The point to touch on `now`, if the control the model chose is still there.
    private func target(_ i: JSONValue, on now: Screen) throws -> (x: Double, y: Double, name: String) {
        let changed = ToolError(message: "not run: the screen changed, look again")
        guard let shown else { throw ToolError(message: "call phone_look first") }
        guard shown.app == now.app else { throw changed }
        if let n = i["n"]?.int {
            guard let e = shown.elements.first(where: { $0.index == n }) else { throw ToolError(message: "there is no element \(n); the last list has \(shown.elements.count)") }
            guard let same = now.elements.first(where: { $0.kind == e.kind && $0.label == e.label && $0.identifier == e.identifier && abs($0.centerX - e.centerX) < 8 && abs($0.centerY - e.centerY) < 8 })
            else { throw changed }
            return (same.centerX, same.centerY, "\(same.kind) \"\(same.name.prefix(80))\"")
        }
        guard let x = i["x"]?.double, let y = i["y"]?.double else { throw ToolError(message: "give n, or x and y") }
        guard x >= 0, y >= 0, x <= now.width, y <= now.height else { throw ToolError(message: "the point is off the screen") }
        let old = shown.elements(atX: x, y: y).map { $0.kind + $0.name }, new = now.elements(atX: x, y: y)
        guard old == new.map({ $0.kind + $0.name }) else { throw changed }
        return (x, y, new.first.map { "\($0.kind) \"\($0.name.prefix(80))\"" } ?? "the point \(Int(x)),\(Int(y))")
    }

    private func tap(_ i: JSONValue) async throws -> [Block] {
        var now = try await lookInApp()
        var t = try target(i, on: now)
        try refuse(t.x, t.y, on: now, byPoint: i["n"] == nil)
        if let risk = try await risk(t.x, t.y, on: now) {
            try await ask(risk, app: now.app)
            // The user may have taken a while. The same control must still be there.
            now = try await lookInApp()
            t = try target(i, on: now)
            try refuse(t.x, t.y, on: now, byPoint: i["n"] == nil)
        }
        onStatus("Tapping \(t.name)")
        let hit = now.element(atX: t.x, y: t.y)
        trust = ScreenTrust.after(tapAtX: t.x, y: t.y, on: now, from: trust)
        let key = trust == .asSeen
        if !key { field = hit?.isTextInput == true ? hit : nil; seen = nil }
        try await phone?.tap(x: t.x, y: t.y)
        // A run of keypad taps is read once, at the end.
        if key { return [.text("tapped \(t.name)")] }
        return try await receipt("tapped \(t.name)", before: now, brief: trust == .focusOnly)
    }

    private func type(_ text: String, submit: Bool) async throws -> [Block] {
        let s = try await lookInApp()
        guard let f = field else { throw ToolError(message: "tap the text field first") }
        guard !Self.isSecret(f), !s.elements.contains(where: { $0.kind == "SecureTextField" }) else { throw ToolError(message: Self.secret) }
        // A line break is the Return key, which can send. It has its own check.
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        trust = .focusOnly
        seen = nil
        if !line.isEmpty {
            onStatus("Typing")
            try await phone?.type(line)
        }
        let done = line.isEmpty ? "" : "typed into \"\(f.name.prefix(60))\""
        guard submit else {
            guard !line.isEmpty else { throw ToolError(message: "text is empty") }
            return try await receipt(done, before: s, brief: true)
        }
        var now = try await settled(for: 2)
        guard !isNeutral(now), now.app == s.app else { throw ToolError(message: "not run: the screen changed, look again") }
        let context = "site: \(theName(now.app))\ncontrol: the Return key while typing in \(f.kind) \"\(f.name.prefix(80))\"\nnearby text: \(near(f, on: now))"
        if let risk = await second(RiskGate.riskOfReturn(in: now), name: "Return", key: "return|\(f.kind)|\(f.name)", context: context) {
            guard !acted, line.isEmpty else { throw ToolError(message: "\(done.isEmpty ? "" : done + ", but Return was not pressed: ")this needs the user's approval; send phone_type with empty text and submit true alone in your next reply") }
            try await ask(risk, app: now.app)
            now = try await lookInApp()
            guard now.app == s.app, !now.elements.contains(where: { $0.kind == "SecureTextField" }) else { throw ToolError(message: "not run: the screen changed, look again") }
        }
        trust = .unknown
        field = nil
        try await phone?.enter()
        return try await receipt(done.isEmpty ? "pressed Return" : done + " and pressed Return", before: s)
    }

    // MARK: - Safety

    private static let secret = "refused: this is a place for a password, code or payment detail. Ask the user to fill it in, then end your turn"
    static func isSecret(_ e: ScreenElement) -> Bool {
        e.kind == "SecureTextField" || (e.isTextInput && (e.label + " " + e.identifier).range(
            of: #"pass ?(word|code|key)|\bpin\b(?! ?code)|\botp\b|one.?time|(verification|security|auth\w*|confirmation|sms|2fa) ?code|\bcv[vc]2?\b|card ?(number|no)|expir|\biban\b|account ?(number|no)|\bupi\b|पासवर्ड|ओटीपी"#,
            options: [.regularExpression, .caseInsensitive]) != nil)
    }
    private static func isHumanCheck(_ e: ScreenElement) -> Bool {
        e.name.count < 160 && e.name.range(of: #"captcha|not a robot|(verify|confirm|prove).{0,20}human|select all (images|squares)|slide to verify"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// What no approval can allow.
    private func refuse(_ x: Double, _ y: Double, on s: Screen, byPoint: Bool) throws {
        let under = s.elements(atX: x, y: y)
        if under.contains(where: Self.isSecret) { throw ToolError(message: Self.secret) }
        // The keys of the keyboard are not listed, so a point could type into a secret field.
        if byPoint, s.keyboard, s.elements.contains(where: Self.isSecret) { throw ToolError(message: Self.secret) }
        if under.contains(where: Self.isHumanCheck) || s.elements.contains(where: { $0.name.range(of: "select all (images|squares)", options: [.regularExpression, .caseInsensitive]) != nil }) {
            throw ToolError(message: "refused: this is a check for humans. Ask the user to do it, then end your turn")
        }
    }

    private func risk(_ x: Double, _ y: Double, on s: Screen) async throws -> Risk? {
        let rule = RiskGate.risk(atX: x, y: y, in: s)
        guard let hit = s.element(atX: x, y: y) else {
            // Nothing is listed there, so nothing can be judged by its name.
            return acted ? try alone() : Risk(category: "unknown", name: "an unnamed place at \(Int(x)),\(Int(y))")
        }
        var found = rule
        if rule == nil, !hit.isKey, !hit.isTextInput {
            let context = "site: \(theName(s.app))\ncontrol: \(hit.kind) \"\(hit.name.prefix(200))\"\(hit.identifier.isEmpty ? "" : " id \(hit.identifier.prefix(60))")\nnearby text: \(near(hit, on: s))"
            found = await second(nil, name: hit.name, key: "\(s.app)|\(hit.kind)|\(hit.name)|\(hit.identifier)", context: context)
        }
        return found == nil || !acted ? found : try alone()
    }

    private func alone() throws -> Risk? { throw ToolError(message: "this needs the user's approval; send it alone in your next reply") }

    /// The small model's opinion on what the rules let through. It can only add a question.
    private func second(_ rule: Risk?, name: String, key: String, context: String) async -> Risk? {
        if let rule { return rule }
        if let known = opinions[key] { return known == "none" ? nil : Risk(category: known, name: name) }
        guard let d = await decisions?.decide(.click, context: context) else { return nil }
        let choice = d.choice != "none" ? d.choice : d.other ?? "none"
        opinions[key] = choice
        return choice == "none" ? nil : Risk(category: choice, name: name)
    }

    private func near(_ e: ScreenElement, on s: Screen) -> String {
        s.elements.filter { $0 != e }.sorted { abs($0.centerY - e.centerY) < abs($1.centerY - e.centerY) }.prefix(8).map { String($0.name.prefix(60)) }.joined(separator: " | ")
    }

    private func ask(_ risk: Risk, app: String) async throws {
        onStatus("Waiting for you")
        guard await permissions.approve(risk, host: theName(app)) else {
            try Task.checkCancellation()
            throw ToolError(message: permissions.unanswered ? "not done: the user did not answer in time, which counts as no" : "the user denied \"\(risk.name.prefix(80))\"")
        }
        try Task.checkCancellation()
    }
}
