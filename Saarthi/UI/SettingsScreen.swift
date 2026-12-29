import SwiftUI

struct SettingsScreen: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var keyMessage: String?
    @State private var confirmClear = false

    var body: some View {
        @Bindable var settings = app.settings
        NavigationStack {
            Form {
                Section {
                    SecureField(settings.hasKey ? "Replace saved key" : "sk-ant-…", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Save key") {
                        keyMessage = settings.saveKey(key) ? "Key saved." : "The Keychain refused the key. Unlock the phone and try again."
                        key = ""
                    }
                    .disabled(key.isEmpty)
                    if settings.hasKey { Button("Remove key", role: .destructive) { settings.saveKey(""); keyMessage = "Key removed." } }
                } header: { Text("Anthropic API key") } footer: {
                    Text(app.loop.lastError == APIError.keyRejected.message ? "API key rejected. Paste a valid key." : keyMessage ?? "Stored in this iPhone’s Keychain and sent only to api.anthropic.com.")
                }

                Section("Model") {
                    Picker("Model", selection: $settings.model) {
                        ForEach(Settings.models, id: \.self) { Text($0).tag($0) }
                        if !Settings.models.contains(settings.model) { Text(settings.model).tag(settings.model) }
                    }
                    TextField("Other model ID", text: $settings.model).textInputAutocapitalization(.never).autocorrectionDisabled()
                }

                Section {
                    Picker("Mode", selection: Binding(get: { app.permissions.mode }, set: { m in
                        // The confirmation belongs to the browser screen, so leave this sheet first.
                        if m == .auto, !settings.autoConfirmed { dismiss(); Task { try? await Task.sleep(for: .seconds(0.6)); app.setMode(m) } }
                        else { app.setMode(m) }
                    })) {
                        ForEach(PermissionMode.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Ask in notifications", isOn: Binding(get: { settings.askInNotifications }, set: { on in
                        if on { Task { settings.askInNotifications = await Questions.requestPermission() } } else { settings.askInNotifications = false }
                    }))
                    Toggle("Allow JavaScript tool", isOn: $settings.allowJavaScript)
                    LabeledContent("Token budget") {
                        TextField("0", value: $settings.tokenBudget, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } header: { Text("Agent") } footer: {
                    Text("With notifications on, you can answer Saarthi’s questions while you use another app. A question without an answer after 90 seconds counts as no. The token budget is per task and counts cached tokens. 0 means no limit.")
                }

                Section {
                    NavigationLink("Hands") { HandsScreen() }
                } footer: { Text("Lets Saarthi work in the real Safari and Chrome of this iPhone. Needs a Mac to set up.") }

                Section("Sites always allowed") {
                    if app.permissions.standingHosts.isEmpty { Text("None").foregroundStyle(.secondary) }
                    ForEach(app.permissions.standingHosts, id: \.self) { h in
                        HStack {
                            Text(h)
                            Spacer()
                            Button("Remove", role: .destructive) { app.permissions.revoke(h) }.buttonStyle(.borderless)
                        }
                    }
                }

                Section {
                    Button("Clear chat") { Task { await app.newChat() } }
                    Button("Clear website data", role: .destructive) { confirmClear = true }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("This signs you out of every site.", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear website data", role: .destructive) { Task { await app.tabs.clearWebsiteData() } }
            }
            .onDisappear {
                settings.tokenBudget = max(0, settings.tokenBudget)
                if settings.model.trimmingCharacters(in: .whitespaces).isEmpty { settings.model = "claude-sonnet-5-6" }
            }
        }
        .tint(.agent)
    }
}
