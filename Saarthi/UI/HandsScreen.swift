import SwiftUI

/// What Hands costs, pairing with the second app, and the apps it may use.
struct HandsScreen: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var asSheet = false
    @State private var pairing = false
    @State private var problem: String?
    @State private var name = ""
    @State private var searching = false
    @State private var found: [HandsApp] = []
    @State private var appMessage: String?

    var body: some View {
        Form {
            if app.settings.handsAccepted { pair; allowed; costs } else { costs; accept }
        }
        .navigationTitle("Hands")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if asSheet { Button("Done") { dismiss() } } }
    }

    private var costs: some View {
        Section {
            row("eye", "Everything on the screen of the app in use goes to the model, with a picture when it asks for one. Close private pages and messages first.")
            row("person.badge.key", "Your own logins are active. Saarthi asks you before it pays, sends, deletes or changes an account. No answer in 60 seconds counts as no.")
            row("mic", "The microphone stays on during a task, only to keep Saarthi running in the background. Nothing is recorded or sent.")
            row("laptopcomputer", "It needs Developer Mode and a second app, Saarthi Hands (iOS shows its name as iCTRL), signed with your own Apple account. A Mac installs it once. After a restart of the iPhone it must be made ready again, from a Mac or with the iCTRL app on the iPhone.")
            row("exclamationmark.triangle", "iOS shows “Automation Running” while Saarthi Hands is on. An app like this cannot be in the App Store.")
        } header: { Text("Before you use Hands") } footer: {
            Text("You can stop a task at any time in the Dynamic Island, on the Lock Screen or in Saarthi. It also stops by itself when the iPhone locks, when a system question appears or when another app comes to the front.")
        }
    }

    private var accept: some View { Section { Button("I understand, set up Hands") { app.settings.handsAccepted = true } } }

    private var pair: some View {
        Section {
            // The second app starts its server and comes back here.
            Button("Start Saarthi Hands") {
                openURL(URL(string: "ictrl://start?callback=saarthi://hands")!) { ok in
                    problem = ok ? nil : "Saarthi Hands is not on this iPhone. Install it once with tools/install.sh."
                }
            }
            if let f = app.handsFingerprint {
                LabeledContent("Paired, key") { Text(f).monospaced() }
                Button("Remove pairing", role: .destructive) { app.unpairHands() }.disabled(app.loop.isActive)
            } else {
                Button { Task { pairing = true; problem = await app.pairHands(); pairing = false } } label: {
                    HStack { Text(pairing ? "Allow the request on this iPhone…" : "Pair"); if pairing { Spacer(); ProgressView() } }
                }
                .disabled(pairing)
            }
        } header: { Text("Saarthi Hands") } footer: {
            Text(problem ?? "The key is kept in this iPhone’s Keychain. Whoever holds a paired key can control this iPhone, so allow a pairing request only when you started it yourself a moment ago. After pairing, a short name of the key is shown here.")
        }
    }

    private var allowed: some View {
        Section {
            ForEach(app.handsApps.list) { a in
                HStack {
                    VStack(alignment: .leading) { Text(a.name); Text(a.id).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Remove", role: .destructive) { app.handsApps.remove(a.id) }.buttonStyle(.borderless)
                }
            }
            HStack {
                TextField("Name of another app", text: $name).autocorrectionDisabled().onSubmit(search)
                if searching { ProgressView() } else { Button("Find", action: search).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            ForEach(found) { a in
                Button { add(a) } label: {
                    VStack(alignment: .leading) { Text("Add \(a.name)"); Text(a.id).font(.caption).foregroundStyle(.secondary) }
                }
            }
        } header: { Text("Apps it may use") } footer: {
            Text(appMessage ?? "In every other app Saarthi does nothing and stops. Wallet, password, authenticator, banking, UPI and payment apps, the App Store and Settings can never be added.")
        }
        .disabled(app.loop.isActive)
    }

    private func search() {
        let wanted = name.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return }
        found = []
        // The name alone can be enough to refuse, without asking the runner.
        guard !HandsApps.never(HandsApp(name: wanted, id: "?")) else { return refuse(wanted) }
        guard let client = app.handsClient else { appMessage = "Pair with Saarthi Hands first."; return }
        searching = true
        Task {
            do {
                found = try await client.resolve(wanted)
                appMessage = found.isEmpty ? "No app with this name was found." : nil
            } catch { appMessage = error.localizedDescription }
            searching = false
        }
    }

    private func add(_ a: HandsApp) {
        guard app.handsApps.add(a) else { return refuse(a.name) }
        found = []
        name = ""
        appMessage = nil
    }

    private func refuse(_ name: String) { appMessage = "\(name) can never be used with Hands." }

    private func row(_ icon: String, _ text: String) -> some View { Label { Text(text).font(.subheadline) } icon: { Image(systemName: icon) } }
}
