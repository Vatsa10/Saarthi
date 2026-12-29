import SwiftUI

/// The agent's checklist and notes. Collapsed to one line each so the transcript keeps its room.
struct ProgressSection: View {
    let todo: [TodoItem]
    let notes: [Note]
    var startsOpen = false
    @State private var showTodo: Bool?
    @State private var showNotes: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !todo.isEmpty {
                let done = todo.filter { $0.status == .done }.count
                let current = todo.first { $0.status == .inProgress } ?? todo.first { $0.status == .pending }
                row("Tasks \(done) of \(todo.count)", detail: current?.text, open: $showTodo) {
                    ForEach(todo) { item in
                        Label {
                            Text(item.text + (item.reason.map { ": \($0)" } ?? "")).foregroundStyle(item.status == .done ? .secondary : .primary)
                        } icon: {
                            Image(systemName: icon(item.status)).foregroundStyle(item.status == .blocked ? Color.red : item.status == .pending ? .secondary : Color.agent)
                        }
                        .accessibilityLabel("\(item.text), \(item.status.rawValue.replacingOccurrences(of: "_", with: " "))")
                    }
                }
            }
            if !notes.isEmpty {
                row("Notes (\(notes.count))", detail: nil, open: $showNotes) {
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, n in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).bold()
                            Text(n.content).textSelection(.enabled)
                            if let u = n.url { Text(u).foregroundStyle(.secondary).lineLimit(1) }
                        }
                    }
                }
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func icon(_ s: TodoItem.Status) -> String {
        switch s {
        case .pending: return "circle"
        case .inProgress: return "circle.dotted.circle"
        case .done: return "checkmark.circle.fill"
        case .blocked: return "exclamationmark.octagon"
        }
    }

    private func row<V: View>(_ title: String, detail: String?, open: Binding<Bool?>, @ViewBuilder _ content: () -> V) -> some View {
        let isOpen = open.wrappedValue ?? startsOpen
        return VStack(alignment: .leading, spacing: 6) {
            Button { open.wrappedValue = !isOpen } label: {
                HStack(spacing: 6) {
                    Text(title).bold().monospacedDigit()
                    if !isOpen, let detail { Text(detail).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 0)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").imageScale(.small).foregroundStyle(.secondary)
                }
                .frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                // Tall lists scroll inside the panel; the history screen shows them whole.
                if startsOpen { VStack(alignment: .leading, spacing: 6, content: content) }
                else { ScrollView { VStack(alignment: .leading, spacing: 6, content: content).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 120) }
            }
        }
    }
}
