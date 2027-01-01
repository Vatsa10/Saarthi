import SwiftUI

/// Every question the agent's checks put to the user. The loop waits until it is answered.
struct PermissionCard: View {
    @Environment(AppState.self) private var app
    let card: Card
    @State private var number = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch card.kind {
            case .site(let host, let action):
                title("Saarthi wants to \(action)")
                Text("Allow once covers \(host) until your next message.").detail()
                buttons { deny; always; primary("Allow once", .once) }
            case .script(let host, let code):
                title("Run this script on \(host)?")
                ScrollView { Text(code).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 140)
                buttons { deny; always; primary("Allow once", .once) }
            case .risk(let risk, let host):
                title(risk.opens ? "Open \(risk.name)?" : risk.category == "share" ? "Send \(risk.name) to \(host)?" : risk.category == "dialog" ? "Answer OK to “\(risk.name)” on \(host)?" : "Click “\(risk.name)” on \(host)?")
                if !risk.detail.isEmpty { Text(risk.detail).font(.subheadline.weight(.semibold)).lineLimit(6).textSelection(.enabled) }
                Text(risk.explanation + " Saarthi asks every time.").detail()
                buttons { deny; primary("Approve", .approve) }
            case .plan(let domains, let steps):
                PlanCard(domains: domains, steps: steps)
            case .checkIn(let heading, let message):
                title(heading)
                Text(message).detail()
                buttons { Button("Stop") { app.permissions.answer(.deny) }; primary("Continue", .approve) }
            case .phone(let host, let saved):
                title("Give your number to \(host)?")
                TextField("Mobile number", text: $number).keyboardType(.phonePad).textContentType(.telephoneNumber)
                    .textFieldStyle(.roundedBorder).focused($typing)
                    .onAppear { number = saved; typing = saved.isEmpty }
                Text("Without the country code. Saved in this iPhone’s Keychain for next time.").detail()
                buttons { deny; primary("Fill in", .number(number)).disabled(number.filter(\.isNumber).count < 7) }
            case .code(let host):
                title("Enter the code from \(host)")
                Text("Tap the code field on the page, then the code above the keyboard. Saarthi goes on by itself and never reads the code.").detail()
                buttons { Button("Skip") { app.permissions.answer(.deny) }; primary("Done", .approve) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .overlay(alignment: .top) { Rectangle().fill(Color.agent).frame(height: 2) }
        .accessibilityElement(children: .contain)
    }

    private func title(_ s: String) -> some View { Text(s).font(.headline).accessibilityAddTraits(.isHeader) }
    private var deny: some View { Button("Deny") { app.permissions.answer(.deny) } }
    private var always: some View { Button("Always allow") { app.permissions.answer(.always) } }
    private func primary(_ s: String, _ a: Answer) -> some View { Button(s) { app.permissions.answer(a) }.buttonStyle(.borderedProminent) }
    private func buttons<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        HStack(spacing: 8) { Spacer(minLength: 0); content() }.buttonStyle(.bordered).font(.subheadline.weight(.medium))
    }
}

private extension Text {
    func detail() -> some View { font(.subheadline).foregroundStyle(.secondary) }
}
