import Observation
import UIKit
import WebKit

/// One web view with its navigation state and delegates.
@MainActor @Observable
final class BrowserTab: NSObject, Identifiable {
    let id: Int
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var loadError: String?

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored weak var manager: TabManager?
    /// Things worth telling the agent about its last action: dialogs, blocked links, downloads.
    @ObservationIgnored var notes: [String] = []
    /// The address of the last PDF this tab loaded.
    @ObservationIgnored var pdf: URL?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var offering = false
    @ObservationIgnored private var lastCrash = Date.distantPast

    init(id: Int, configuration: WKWebViewConfiguration) {
        self.id = id
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), configuration: configuration)
        super.init()
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.navigationDelegate = self
        webView.uiDelegate = self
        func watch<V>(_ key: KeyPath<WKWebView, V>, _ apply: @escaping (BrowserTab, WKWebView) -> Void) {
            observations.append(webView.observe(key, options: [.initial]) { [weak self] w, _ in
                MainActor.assumeIsolated { if let self { apply(self, w) } }
            })
        }
        watch(\.url) { $0.url = $1.url }
        watch(\.title) { $0.title = $1.title ?? "" }
        watch(\.isLoading) { $0.isLoading = $1.isLoading }
        watch(\.estimatedProgress) { $0.progress = $1.estimatedProgress }
        watch(\.canGoBack) { $0.canGoBack = $1.canGoBack }
        watch(\.canGoForward) { $0.canGoForward = $1.canGoForward }
    }

    var host: String? { Host.of(webView.url) }
    var showsPDF: Bool { pdf != nil && webView.url == pdf }

    func load(_ url: URL) {
        loadError = nil
        webView.load(URLRequest(url: url))
    }

    func takeNotes() -> [String] {
        defer { notes = [] }
        return notes
    }
}

extension BrowserTab: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload {
            let link = action.request.url.flatMap { ["http", "https"].contains($0.scheme) ? $0.absoluteString : nil }
            notes.append("download blocked; this browser does not save files" + (link.map { ". A PDF or a text file can be read in a tab: \($0.prefix(500))" } ?? ""))
            return decisionHandler(.cancel)
        }
        let url = action.request.url
        let scheme = url?.scheme?.lowercased() ?? ""
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        if mainFrame, action.navigationType == .formResubmitted {
            // Sending a form again can order or pay a second time.
            loadError = "Reloading this page would send its form again."
            notes.append("not reloaded: that would send the form again. Go back to the site another way, and check first whether it went through")
            return decisionHandler(.cancel)
        }
        if mainFrame, let url, manager?.hold(self, url, isPost: action.request.httpMethod == "POST", decide: decisionHandler) == true { return }
        if ["http", "https"].contains(scheme) || url?.absoluteString == "about:blank" || (!mainFrame && ["about", "blob", "data"].contains(scheme)) {
            return decisionHandler(.allow)
        }
        // A UPI payment or a phone call is the user's to make: iOS asks before it opens the other app. The agent never opens one.
        if let url, manager?.agentIsActing != true, manager?.agentIsWorking() != true, action.navigationType == .linkActivated || Self.handOff.contains(scheme), !["file", "data", "blob", "javascript", "about"].contains(scheme) {
            if mainFrame { offer(url) }
            return decisionHandler(.cancel)
        }
        notes.append("blocked a link to another app (\(scheme):). Only the user can open it, by pressing it themselves")
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, response.response.mimeType == "application/pdf" { pdf = response.response.url }
        if response.canShowMIMEType { return decisionHandler(.allow) }
        notes.append("download blocked; this browser does not download files")
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loadError = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ error: Error) {
        let e = error as NSError
        // Cancelled, or a policy decision made above.
        if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
        loadError = e.localizedDescription
        notes.append("the page failed to load: \(e.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Reload once; a page that keeps crashing stays down.
        guard Date().timeIntervalSince(lastCrash) > 30 else { loadError = "This page keeps crashing."; return }
        lastCrash = Date()
        notes.append("the page crashed and was reloaded")
        webView.reload()
    }
}

extension BrowserTab: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        manager?.openPopup(from: self, configuration: configuration)
    }

    func webViewDidClose(_ webView: WKWebView) { manager?.close(id) }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        dialog(message, frame, cancel: false, prompt: nil) { _, _ in completionHandler() }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        dialog(message, frame, cancel: true, prompt: nil) { ok, _ in completionHandler(ok) }
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        dialog(prompt, frame, cancel: true, prompt: defaultText ?? "") { ok, text in completionHandler(ok ? text : nil) }
    }

    private static let handOff: Set<String> = ["upi", "tel", "mailto", "sms", "intent"]

    private func offer(_ url: URL) {
        guard !offering, var top = webView.window?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        offering = true
        let alert = UIAlertController(title: "Open another app?", message: "\(host ?? "This page") wants to open a \(url.scheme ?? "") link.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.offering = false })
        alert.addAction(UIAlertAction(title: "Open", style: .default) { [weak self] _ in
            self?.offering = false
            UIApplication.shared.open(url) { if !$0 { self?.notes.append("no app opened the \(url.scheme ?? "") link") } }
        })
        top.present(alert, animated: true)
    }

    private func dialog(_ message: String, _ frame: WKFrameInfo, cancel: Bool, prompt: String?, done: @escaping (Bool, String?) -> Void) {
        if manager?.agentIsActing == true {
            if cancel, prompt == nil, let agreed = manager?.acceptDialog, agreed == String(message.prefix(300)) {
                manager?.acceptDialog = nil
                notes.append("the page asked \"\(agreed)\" and was answered OK, as the user agreed")
                return done(true, nil)
            }
            notes.append("dialog \(cancel ? "cancelled" : "dismissed"): \"\(message.prefix(300))\"" + (cancel && prompt == nil ? ". If the task needs OK here, click again with accept_dialog set to exactly this text; the app then asks the user" : ""))
            return done(false, nil)
        }
        var top = webView.window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        guard let top else { return done(false, nil) }
        let alert = UIAlertController(title: frame.securityOrigin.host, message: message, preferredStyle: .alert)
        if let prompt { alert.addTextField { $0.text = prompt } }
        if cancel { alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(false, nil) }) }
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done(true, alert.textFields?.first?.text) })
        top.present(alert, animated: true)
    }
}
