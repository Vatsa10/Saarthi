import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SaarthiWidgets: WidgetBundle {
    var body: some Widget {
        TaskLiveActivity()
        if #available(iOS 18, *) { StartControl() }
    }
}

@available(iOS 18, *)
struct StartControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.yourname.Saarthi.start") {
            ControlWidgetButton(action: StartTaskIntent()) { Label("Ask Saarthi", systemImage: "globe") }
        }
        .displayName("Ask Saarthi")
        .description("Opens Saarthi ready for a task.")
    }
}

struct TaskLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TaskActivity.self) { c in
            HStack(spacing: 12) {
                PhaseIcon(phase: c.state.phase).font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.state.step).font(.headline).lineLimit(1)
                    Text(c.attributes.request).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                StopButton(phase: c.state.phase)
            }
            .padding(16)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { PhaseIcon(phase: c.state.phase).font(.title2).padding(.leading, 6) }
                DynamicIslandExpandedRegion(.center) { Text(c.state.step).font(.headline).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) { StopButton(phase: c.state.phase) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(c.attributes.request).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                }
            } compactLeading: { PhaseIcon(phase: c.state.phase) } compactTrailing: {
                Text(c.state.step).font(.caption.weight(.semibold)).lineLimit(1).frame(maxWidth: 92)
            } minimal: { PhaseIcon(phase: c.state.phase) }
        }
    }
}

private struct PhaseIcon: View {
    let phase: TaskActivity.Phase
    var body: some View {
        let (icon, color, name): (String, Color, String) = switch phase {
        case .working: ("globe", Color(red: 0.85, green: 0.47, blue: 0.34), "Working")
        case .waiting: ("questionmark.circle.fill", .yellow, "Waiting for you")
        case .paused: ("pause.circle.fill", .yellow, "Paused")
        case .done: ("checkmark.circle.fill", .green, "Done")
        case .failed: ("exclamationmark.circle.fill", .red, "Not finished")
        }
        Image(systemName: icon).foregroundStyle(color).accessibilityLabel(name)
    }
}

private struct StopButton: View {
    let phase: TaskActivity.Phase
    var body: some View {
        if phase != .done, phase != .failed {
            Button(intent: StopTaskIntent()) { Label("Stop", systemImage: "stop.fill").font(.caption.weight(.semibold)) }.tint(.red)
        }
    }
}
