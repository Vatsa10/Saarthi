import SwiftUI
import WebKit

/// Hosts the selected tab's web view and swaps it when the selection changes.
struct WebViewContainer: UIViewRepresentable {
    let tab: BrowserTab

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ host: UIView, context: Context) {
        let web = tab.webView
        guard web.superview !== host else { return }
        host.subviews.forEach { $0.removeFromSuperview() }
        web.frame = host.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(web)
    }
}
