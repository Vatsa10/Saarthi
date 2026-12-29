import SwiftUI

struct PlanCard: View {
    @Environment(AppState.self) private var app
    let domains: [String]
    let steps: [String]
    @State private var note = ""

    var body: some View {
        Text("Saarthi’s plan").font(.headline).accessibilityAddTraits(.isHeader)
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { Text("\($0.offset + 1). \($0.element)") }
                Text("Sites: \(domains.joined(separator: ", "))").foregroundStyle(.secondary).padding(.top, 4)
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 200)
        TextField("What to change (optional)", text: $note).textFieldStyle(.roundedBorder).font(.subheadline)
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button("Reject") { app.permissions.answer(.reject(note)) }.buttonStyle(.bordered)
            Button("Approve") { app.permissions.answer(.approve) }.buttonStyle(.borderedProminent)
        }
        .font(.subheadline.weight(.medium))
    }
}
