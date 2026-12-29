import AppIntents

/// Makes "Ask Saarthi" available to the Action button, Shortcuts and Siri without any setup.
struct SaarthiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartTaskIntent(), phrases: ["Ask \(.applicationName)", "Start \(.applicationName)"], shortTitle: "Ask Saarthi", systemImageName: "globe")
    }
}
