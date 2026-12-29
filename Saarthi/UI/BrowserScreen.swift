import SwiftUI

extension Color {
    /// Marks everything that belongs to the agent. Matches the ring drawn on the page.
    static let agent = Color(red: 0.85, green: 0.47, blue: 0.34)
}

struct BrowserScreen: View {
    @Environment(AppState.self) private var app
    @State private var expanded = false
    @State private var showTabs = false

    var body: some View {
        @Bindable var app = app
        GeometryReader { geo in
            VStack(spacing: 0) {
                AddressBar(tab: app.tabs.selected, showTabs: $showTabs)
                ZStack {
                    WebViewContainer(tab: app.tabs.selected)
                    if let e = app.tabs.selected.loadError {
                        ContentUnavailableView("Page did not load", systemImage: "wifi.exclamationmark", description: Text(e))
                            .background(Color(.systemBackground))
                    } else if app.tabs.selected.url == nil {
                        StartView()
                    }
                }
                .clipped()
                .overlay {
                    if app.loop.state == .running, !app.loop.chat.hands {
                        Rectangle().strokeBorder(Color.agent, lineWidth: 3).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                if let r = app.loop.interrupted, !app.loop.isActive { ResumeBanner(run: r) }
                if let card = app.permissions.card {
                    PermissionCard(card: card).id(card.id)
                        .frame(maxHeight: geo.size.height * 0.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                AgentPanel(expanded: $expanded, height: geo.size.height * 0.45)
            }
        }
        .tint(.agent)
        .sheet(isPresented: $showTabs) { TabSwitcher() }
        .sheet(isPresented: $app.showSettings) { SettingsScreen() }
        .sheet(isPresented: $app.showHands) { NavigationStack { HandsScreen(asSheet: true) }.tint(.agent) }
        .alert("Turn on Auto?", isPresented: $app.confirmAuto) {
            Button("Turn on Auto") { app.acceptAuto() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("""
            Auto skips:
            • the question before each new site
            • plans
            • the check-in every 50 steps

            It still asks before purchases, sends, deletions and account changes, and never touches passwords, codes, card fields or CAPTCHAs. \
            Long runs use more tokens; you can set a budget in Settings.
            """)
        }
    }
}

/// Offered at launch when the last run was cut off.
private struct ResumeBanner: View {
    @Environment(AppState.self) private var app
    let run: TaskRun
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Unfinished task").font(.subheadline.bold())
                Text(run.prompt).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Discard") { app.loop.discardInterrupted() }.buttonStyle(.bordered)
            Button("Resume") { app.resume() }.buttonStyle(.borderedProminent)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
    }
}

/// Shown while a tab is blank.
private struct StartView: View {
    @Environment(AppState.self) private var app
    var body: some View {
        VStack(spacing: 16) {
            if app.settings.hasKey {
                Text("Where to?").font(.title2.bold())
                Text("Enter an address above, or tell Saarthi what you need below.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Text("Add your API key").font(.title2.bold())
                Text("Saarthi calls the Anthropic API directly with your own key. It is stored in this iPhone's Keychain.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Open Settings") { app.showSettings = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
