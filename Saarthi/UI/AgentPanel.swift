import SwiftUI

struct AgentPanel: View {
    @Environment(AppState.self) private var app
    @Binding var expanded: Bool
    let height: CGFloat
    @State private var draft = ""
    @State private var showHistory = false
    @FocusState private var typing: Bool
    @State private var voice = Voice()
    @State private var opened: URL?

    private var loop: AgentLoop { app.loop }

    var body: some View {
        VStack(spacing: 0) {
            handle
            if loop.isActive { statusLine }
            if let p = voice.problem { Text(p).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.bottom, 6) }
            if expanded {
                header
                ProgressSection(todo: loop.chat.todo, notes: loop.chat.notes).padding(.horizontal, 16)
                Transcript()
            }
            inputRow
        }
        .frame(height: expanded ? height : nil)
        .background(Color(.systemBackground))
        .overlay(alignment: .top) { Divider() }
        .animation(.snappy(duration: 0.25), value: expanded)
        .sheet(isPresented: $showHistory) { HistoryScreen() }
        .onAppear(perform: startIfAsked)
        .onReceive(NotificationCenter.default.publisher(for: .startTask)) { _ in startIfAsked() }
        .onChange(of: loop.state) { old, new in if old == .idle, new != .idle { expanded = true } }
    }

    private var handle: some View {
        Button { expanded.toggle() } label: {
            Capsule().fill(Color(.tertiaryLabel)).frame(width: 36, height: 5).frame(maxWidth: .infinity).frame(height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { expanded = $0.translation.height < 0 })
        .accessibilityLabel(expanded ? "Collapse chat" : "Expand chat")
    }

    private var statusLine: some View {
        HStack(spacing: 8) {
            if app.permissions.mode == .auto {
                Text("Auto").font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 2)
                    .foregroundStyle(.white).background(Color.agent, in: Capsule())
            }
            Text(loop.state == .paused ? "Paused" : loop.status).lineLimit(1)
            Spacer(minLength: 8)
            Text("\(loop.taskTokens.formatted(.number.notation(.compactName))) tokens").monospacedDigit()
                .accessibilityLabel("\(loop.taskTokens) tokens used by this task")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Menu {
                Picker("Mode", selection: Binding(get: { app.permissions.mode }, set: app.setMode)) {
                    ForEach(PermissionMode.allCases) { Text($0.title).tag($0) }
                }
            } label: {
                HStack(spacing: 4) { Text(app.permissions.mode.title); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(app.settings.model.replacingOccurrences(of: "claude-", with: "")).lineLimit(1)
                Text("\(loop.chat.usage.total.formatted(.number.notation(.compactName))) in chat").monospacedDigit()
            }
            .font(.caption2).foregroundStyle(.secondary)
            Button { showHistory = true } label: { Image(systemName: "clock.arrow.circlepath").frame(minHeight: 36) }.accessibilityLabel("Task history")
            Button { Task { await app.newChat(hands: true) } } label: {
                // Filled while this chat is one that works in the phone's apps.
                Image(systemName: loop.chat.hands ? "hand.tap.fill" : "hand.tap").foregroundStyle(loop.chat.hands ? .white : Color.agent)
                    .padding(6).background(loop.chat.hands ? Color.agent : .clear, in: Circle()).frame(minHeight: 36)
            }
            .accessibilityLabel("New Hands chat").accessibilityValue(loop.chat.hands ? "This is a Hands chat" : "")
            Button("New chat") { Task { await app.newChat() } }
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, 16)
        .frame(minHeight: 36)
    }

    private var inputRow: some View {
        HStack(spacing: 10) {
            Circle().fill(loop.state == .running ? Color.agent : loop.state == .paused ? .yellow : Color(.tertiaryLabel))
                .frame(width: 8, height: 8).accessibilityHidden(true)
            TextField(loop.isActive ? "Working…" : voice.listening ? "Listening…" : loop.chat.hands ? "What should Saarthi do in your apps?" : "What should Saarthi do?", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($typing)
                .accessibilityLabel("Message")
            if loop.isActive {
                round("stop.fill", "Stop") { loop.stop() }
            } else if voice.listening {
                round("waveform", "Stop listening") { voice.stop() }
            } else if draft.isEmpty {
                round("mic.fill", "Speak", action: listen)
            } else {
                round("arrow.up", "Send", action: send).disabled(app.routing || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func round(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).fontWeight(.semibold).frame(width: 24, height: 24) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.circle).accessibilityLabel(label)
    }

    private func listen() {
        typing = false
        opened = nil
        Task {
            await voice.start(onText: { text in
                draft = text
                if opened == nil, !loop.isActive, !loop.chat.hands, let u = SpokenText.earlySite(text) { opened = u; app.tabs.selected.load(u) }
            }, onEnd: { text in
                draft = text
                // "Go back" and the like are done at once. A task waits for Send, because words can be misheard.
                if !loop.isActive, !loop.chat.hands, LocalCommand(text) != nil { send() }
            })
        }
    }

    private func startIfAsked() {
        guard StartTaskIntent.pending else { return }
        StartTaskIntent.pending = false
        expanded = true
        typing = !loop.isActive
    }

    private func send() {
        if app.send(draft) { draft = "" }
        typing = false
    }
}

private struct Transcript: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let items = app.loop.chat.items
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if items.isEmpty {
                    Text(app.loop.chat.hands ? "This chat works in Safari and Chrome, with your logins. Try “Open Safari and find the opening hours of the city library.”" : "Try “Open news.ycombinator.com and tell me the top three stories.”").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(items) { ChatItemView(item: $0) }
                if !app.loop.streaming.isEmpty { Text(app.loop.streaming).font(.subheadline) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .defaultScrollAnchor(items.isEmpty ? .top : .bottom)
    }
}

struct ChatItemView: View {
    let item: ChatItem
    var body: some View {
        switch item.kind {
        case .user:
            Text(item.text).font(.subheadline).padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
        case .assistant:
            Text(LocalizedStringKey(item.text)).font(.subheadline).textSelection(.enabled)
        case .tool:
            Label(item.text, systemImage: item.failed ? "exclamationmark.circle" : "checkmark.circle")
                .font(.caption).lineLimit(1)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color(.secondarySystemBackground), in: Capsule())
        case .note:
            Text(item.text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
    }
}
