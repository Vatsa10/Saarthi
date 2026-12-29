import SwiftUI

struct AddressBar: View {
    @Environment(AppState.self) private var app
    let tab: BrowserTab
    @Binding var showTabs: Bool
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 2) {
            icon("chevron.left", "Back") { tab.webView.goBack() }.disabled(!tab.canGoBack)
            icon("chevron.right", "Forward") { tab.webView.goForward() }.disabled(!tab.canGoForward)
            HStack(spacing: 4) {
                TextField("Search or enter address", text: $text)
                    .focused($editing)
                    .keyboardType(.webSearch)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { if let u = AddressInput.url(text) { tab.load(u) } }
                    .accessibilityLabel("Address")
                if tab.url != nil {
                    Button {
                        if tab.isLoading { tab.webView.stopLoading() } else { tab.webView.reload() }
                    } label: { Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise").font(.footnote.weight(.semibold)).frame(width: 32, height: 36) }
                        .accessibilityLabel(tab.isLoading ? "Stop loading" : "Reload")
                }
            }
            .padding(.leading, 12)
            .frame(minHeight: 36)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            Button { showTabs = true } label: {
                Text("\(app.tabs.tabs.count)").font(.footnote.bold().monospacedDigit())
                    .frame(width: 24, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(lineWidth: 1.5))
                    .frame(width: 40, height: 44)
            }
            .accessibilityLabel("Tabs, \(app.tabs.tabs.count) open")
            icon("gearshape", "Settings") { app.showSettings = true }
        }
        .padding(.horizontal, 6)
        .overlay(alignment: .bottom) {
            if tab.isLoading { ProgressView(value: tab.progress).progressViewStyle(.linear).frame(height: 2) } else { Divider() }
        }
        .onAppear(perform: show)
        .onChange(of: tab.url) { show() }
        .onChange(of: tab.id) { show() }
        .onChange(of: editing) { show() }
    }

    /// The host when idle, so it is clear whose page this is; the full URL while editing.
    private func show() { text = editing ? tab.url?.absoluteString ?? "" : Host.of(tab.url) ?? "" }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).frame(width: 36, height: 44) }.accessibilityLabel(label)
    }
}
