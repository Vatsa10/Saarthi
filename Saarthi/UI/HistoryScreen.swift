import SwiftUI

struct HistoryScreen: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var runs: [TaskRun] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(runs) { r in
                    NavigationLink {
                        RunDetail(run: r) { dismiss(); Task { await app.runAgain(r.prompt) } }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.prompt).lineLimit(2)
                            Text("\(r.status.title) · \(r.created.formatted(date: .abbreviated, time: .shortened)) · \(r.steps) steps · \(r.usage.total.formatted(.number.notation(.compactName))) tokens")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { i in
                    i.forEach { app.loop.runs.delete(runs[$0].id) }
                    runs.remove(atOffsets: i)
                }
            }
            .overlay { if runs.isEmpty { ContentUnavailableView("No tasks yet", systemImage: "clock", description: Text("Tasks you give Saarthi appear here.")) } }
            .navigationTitle("Task history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .tint(.agent)
        .onAppear { runs = app.loop.runs.all() }
    }
}

private struct RunDetail: View {
    let run: TaskRun
    let again: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(run.prompt).font(.headline).textSelection(.enabled)
                if let e = run.error { Label(e, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.secondary) }
                if let a = run.finalAnswer {
                    Text(LocalizedStringKey(a)).textSelection(.enabled)
                    HStack {
                        Button("Copy") { UIPasteboard.general.string = a }
                        ShareLink("Share", item: a)
                    }
                    .buttonStyle(.bordered)
                }
                ProgressSection(todo: run.todo, notes: run.notes, startsOpen: true)
                Divider()
                ForEach(run.items) { ChatItemView(item: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .navigationTitle(run.status.title)
        .toolbar { Button("Run again", action: again) }
    }
}
