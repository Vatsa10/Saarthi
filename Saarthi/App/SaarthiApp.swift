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
                #if DEBUG
                .task { await app.runLaunchArguments() }
                #endif
        }
    }
}
