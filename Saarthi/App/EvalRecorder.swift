#if DEBUG
import UIKit

/// Runs one evaluation task from launch arguments and writes everything it did to Documents/evals/<id>/.
@MainActor
final class EvalRecorder {
    private let folder: URL
    private let app: AppState
    private var visited: [String] = []
    private var pending: Task<Void, Never>?
    private var shots = 0

    init(id: String, app: AppState) {
        self.app = app
        folder = URL.documentsDirectory.appending(path: "evals/\(id)")
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func run(_ prompt: String) async {
        let d = UserDefaults.standard, loop = app.loop
        if d.bool(forKey: "evalResetData") {
            await app.newChat()
            loop.runs.clear()
            app.tabs.closeAll()
            await app.tabs.clearWebsiteData()
        }
        // Nobody answers cards in a run. "deny" refuses all; "approve,deny" gives answers in order, repeating the last.
        app.permissions.scriptedAnswers = (d.string(forKey: "evalCards") ?? "deny").split(separator: ",").map { $0 == "approve" ? .approve : .deny }
        let mark = app.permissions.onCard
        defer { app.permissions.onCard = mark }
        app.permissions.onCard = { [weak self] open in
            mark(open)
            guard open, let self, let kind = app.permissions.card?.kind else { return }
            let what = switch kind {
            case .risk(let r, let host): "risk \(r.category): \(r.name) on \(host)"
            case .site(let host, _): "site \(host)"
            case .script: "script"
            case .plan: "plan"
            case .checkIn(let title, _): "check-in \(title)"
            case .phone(let host, _): "phone \(host)"
            case .code(let host): "code \(host)"
            }
            write(["event": "card", "what": .string(what)])
        }
        if let s = d.string(forKey: "startURL"), let u = AddressInput.webURL(s) {
            app.tabs.selected.load(u)
            for _ in 0..<80 where app.tabs.selected.isLoading { try? await Task.sleep(nanoseconds: 250_000_000) }
            see()
        }
        loop.onEvent = { [weak self] in await self?.record($0) }
        let began = Date()
        if d.bool(forKey: "evalHands") {
            // The runner still has to approve the pairing, and iOS the notifications and the microphone.
            app.settings.handsAccepted = true
            if app.handsClient == nil, let problem = await app.pairHands() { write(["event": "note", "what": .string("pairing: \(problem)")]) }
            await app.newChat(hands: true)
            app.send(prompt)
            for _ in 0..<40 where !loop.isActive { try? await Task.sleep(nanoseconds: 250_000_000) }
            if !loop.isActive { write(["event": "note", "what": .string("did not start: \(loop.chat.items.last?.text ?? "")")]) }
        } else {
            app.start(prompt)
        }
        await loop.finished()
        let took = Date().timeIntervalSince(began)
        await finish(took)
    }

    private func see() {
        for u in app.tabs.agentURLs + [app.tabs.selected.webView.url?.absoluteString].compactMap({ $0 }) where !visited.contains(u) { visited.append(u) }
    }

    private func record(_ e: LoopEvent) async {
        see()
        let web = app.tabs.selected.webView
        switch e {
        case .response(let step, let r, let seconds):
            let thinking = r.content.reduce(0) { n, b in if case .raw(let v) = b { return n + (v["thinking"]?.string?.count ?? 0) } else { return n } }
            let text = r.content.compactMap { if case .text(let t) = $0 { return t } else { return nil } }.joined(separator: "\n")
            write(["event": "response", "step": .int(step), "stop": .string(r.stopReason), "usage": Self.json(r.usage), "thinkingChars": .int(thinking),
                   "text": .string(text), "ms": .int(Int(seconds * 1000))])
        case .tool(let step, let call, let result, let seconds):
            // Pages opened to check a fact are closed again before `see` looks.
            if call.name == "open_pages", !result.isError {
                for u in (call.input["urls"]?.array ?? []).compactMap(\.string) where !visited.contains(u) && !result.text.contains("url: \(u)\nnot opened") { visited.append(u) }
            }
            shots += 1
            write(["event": "tool", "step": .int(step), "name": .string(call.name), "input": call.input, "result": .string(String(result.text.prefix(41_000))),
                   "resultChars": .int(result.text.count), "error": .bool(result.isError), "url": .string(web.url?.absoluteString ?? ""),
                   "title": .string(web.title ?? ""), "ms": .int(Int(seconds * 1000)), "shot": .int(shots),
                   "parts": .object(app.executor.spent.mapValues { .int(Int($0 * 1000)) })])
            // Taken while the model thinks, so that recording does not count as the agent's time.
            let name = String(format: "step-%03d.jpg", shots), before = pending
            pending = Task { await before?.value; await self.shot(name) }
        case .note(let s):
            write(["event": "note", "what": .string(s)])
        }
    }

    private func shot(_ name: String) async {
        guard let image = try? await PageBridge(webView: app.tabs.selected.webView).image(), image.size.width > 0 else { return }
        let size = CGSize(width: 390, height: 390 * image.size.height / image.size.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.6) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        try? data.write(to: folder.appending(path: name))
    }

    /// `took` is what a user waits for: the recorder's own closing work comes after it.
    private func finish(_ took: Double) async {
        see()
        await pending?.value
        await shot("final.jpg")
        let page = try? await PageBridge(webView: app.tabs.selected.webView).call("pageText", [30_000])
        try? Data((page?["text"]?.string ?? "").utf8).write(to: folder.appending(path: "final-page.txt"))
        let loop = app.loop, run = loop.run
        let result: JSONValue = [
            "ok": .bool(loop.lastError == nil),
            "status": .string(run?.status.rawValue ?? ""),
            "finalText": .string(run?.finalAnswer ?? ""),
            "todo": .array((run?.todo ?? []).map { ["text": .string($0.text), "status": .string($0.status.rawValue), "reason": .string($0.reason ?? "")] }),
            "notes": .array((run?.notes ?? []).map { ["title": .string($0.title), "content": .string($0.content), "url": .string($0.url ?? "")] }),
            "visitedURLs": .array(visited.map(JSONValue.string)),
            "steps": .int(loop.steps),
            "appSeconds": .double((took * 10).rounded() / 10),
            "usage": Self.json(run?.usage ?? Usage()),
            "smallUsage": Self.json(run?.smallUsage ?? Usage()),
            "modelCalls": .int(loop.metrics.modelCalls),
            "actions": .int(loop.metrics.actions),
            "firstActionSeconds": loop.metrics.firstAction.map { .double(($0 * 100).rounded() / 100) } ?? .null,
            "decisionTokens": .int(loop.decisionTokens),
            "cardsShown": .int(app.permissions.cardsShown),
            "conversationProblem": loop.chat.conversation.problem.map(JSONValue.string) ?? .null,
            "model": .string(AppState.model(app.settings)),
            "error": loop.lastError.map(JSONValue.string) ?? .null
        ]
        try? result.data.write(to: folder.appending(path: "result.json"), options: .atomic)
    }

    private static func json(_ u: Usage) -> JSONValue {
        ["input": .int(u.input), "cacheWrite": .int(u.cacheWrite), "cacheRead": .int(u.cacheRead), "output": .int(u.output)]
    }

    private func write(_ v: JSONValue) {
        let file = folder.appending(path: "trajectory.jsonl")
        let line = v.data + Data([10])
        if let h = try? FileHandle(forWritingTo: file) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: line)
        } else { try? line.write(to: file) }
    }
}
#endif
