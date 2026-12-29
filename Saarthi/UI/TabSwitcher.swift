import SwiftUI

struct TabSwitcher: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(app.tabs.tabs) { t in
                    Button { app.tabs.select(t.id); dismiss() } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(t.title.isEmpty ? "New tab" : t.title).lineLimit(1)
                                Text(Host.of(t.url) ?? "Blank").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if app.tabs.agentTabs.contains(t.id) { Text("Saarthi").font(.caption2.bold()).foregroundStyle(Color.agent) }
                            if t.id == app.tabs.selectedID { Image(systemName: "checkmark").accessibilityLabel("Current") }
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { $0.map { app.tabs.tabs[$0].id }.forEach(app.tabs.close) }
            }
            .navigationTitle("Tabs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("New tab") { app.tabs.newTab(); dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}
