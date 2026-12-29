import Observation
import WebKit

@MainActor @Observable
final class TabManager {
    private(set) var tabs: [BrowserTab] = []
    private(set) var selectedID = 0
    /// Tabs the agent may use, and the one it uses by default.
    private(set) var agentTabs: Set<Int> = []
    var agentActiveID: Int?
    /// True while a tool is touching a page: dialogs are answered and popups join the agent's tabs.
    @ObservationIgnored var agentIsActing = false
    @ObservationIgnored private(set) var popupNote: String?
    @ObservationIgnored private var nextID = 1

    static let world = WKContentWorld.world(name: "Saarthi")
    static let pageScript: String = {
        guard let url = Bundle.main.url(forResource: "PageAgent", withExtension: "js"), let s = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("PageAgent.js is missing from the app bundle")
        }
        return s
    }()

    init() { newTab() }

    var selected: BrowserTab { tabs.first { $0.id == selectedID } ?? tabs[0] }
    func tab(_ id: Int) -> BrowserTab? { tabs.first { $0.id == id } }

    static func configuration() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        c.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        c.allowsInlineMediaPlayback = true
        c.userContentController.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: world))
        return c
    }

    @discardableResult
    func newTab(_ url: URL? = nil, configuration: WKWebViewConfiguration? = nil, select: Bool = true) -> BrowserTab {
        let t = BrowserTab(id: nextID, configuration: configuration ?? Self.configuration())
        nextID += 1
        t.manager = self
        tabs.append(t)
        if select { selectedID = t.id }
        if let url { t.load(url) }
        return t
    }

    func openPopup(from opener: BrowserTab, configuration: WKWebViewConfiguration) -> WKWebView {
        let t = newTab(configuration: configuration)
        if agentIsActing, agentTabs.contains(opener.id) {
            agentTabs.insert(t.id)
            agentActiveID = t.id
            popupNote = "opened tab \(t.id)"
        }
        return t.webView
    }

    func takePopupNote() -> String? {
        defer { popupNote = nil }
        return popupNote
    }

    func select(_ id: Int) { if tab(id) != nil { selectedID = id } }

    func close(_ id: Int) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[i].webView.stopLoading()
        tabs.remove(at: i)
        agentTabs.remove(id)
        if agentActiveID == id { agentActiveID = agentTabs.max() }
        if tabs.isEmpty { newTab() }
        else if selectedID == id { selectedID = tabs[min(i, tabs.count - 1)].id }
    }

    func beginChat() { agentTabs = []; agentActiveID = nil }

    /// The tab on screen when the user sends a message is the one they mean.
    func adoptSelected() {
        agentTabs.insert(selectedID)
        agentActiveID = selectedID
    }

    func adopt(_ t: BrowserTab) {
        agentTabs.insert(t.id)
        agentActiveID = t.id
    }

    var agentTabList: String {
        let lines = tabs.filter { agentTabs.contains($0.id) }.map {
            "tabId \($0.id)\($0.id == agentActiveID ? " (active)" : ""): \"\($0.title.prefix(100))\" \($0.webView.url?.absoluteString ?? "about:blank")"
        }
        return lines.isEmpty ? "none; use tabs_create" : lines.joined(separator: "\n")
    }

    func clearWebsiteData() async {
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}
