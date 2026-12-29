import SwiftUI

@main
struct SaarthiApp: App {
    @State private var app = AppState()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            BrowserScreen()
                .environment(app)
                .onChange(of: phase) { _, p in app.scenePhase(p) }
                // Saarthi Hands comes back here once it runs. Any app can open this, so it only shows the screen.
                .onOpenURL { if $0.host() == "hands" { app.showHands = true } }
                #if DEBUG
                .task { await app.runLaunchArguments() }
                #endif
        }
    }
}
