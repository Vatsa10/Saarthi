import Foundation

/// A message the app acts on itself, without asking the model. Only a whole message counts, as in stardive's `LocalCommand`; see NOTICE.
enum LocalCommand: Equatable {
    case stop, back, reload, scrollDown, scrollUp, newTab
    case open(URL)

    private static let filler: Set<String> = ["please", "ok", "okay", "now", "just"]
    private static let phrases: [String: LocalCommand] = [
        "stop": .stop, "stop it": .stop, "cancel": .stop, "cancel that": .stop,
        "back": .back, "go back": .back, "reload": .reload, "refresh": .reload, "reload the page": .reload, "refresh the page": .reload, "reload page": .reload,
        "scroll down": .scrollDown, "scroll up": .scrollUp, "scroll": .scrollDown,
        "new tab": .newTab, "open new tab": .newTab, "open a new tab": .newTab
    ]

    /// From the decision layer. Anything it does not name exactly is a task.
    init?(choice: String) {
        let all: [String: LocalCommand] = ["stop": .stop, "back": .back, "reload": .reload, "scroll_down": .scrollDown, "scroll_up": .scrollUp, "new_tab": .newTab]
        guard let c = all[choice] else { return nil }
        self = c
    }

    init?(_ message: String) {
        let words = message.lowercased().split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?")) }
            .filter { !$0.isEmpty && !Self.filler.contains($0) }
        if let c = Self.phrases[words.joined(separator: " ")] { self = c; return }
        // Paths can be case-sensitive, so the address comes from the message as written.
        let raw = message.split(whereSeparator: \.isWhitespace).map(String.init).filter { !Self.filler.contains($0.lowercased()) }
        guard raw.count == 2, ["open", "visit"].contains(raw[0].lowercased()), raw[1].contains("."), !raw[1].contains("@"),
              let last = raw[1].last, let u = AddressInput.webURL(".,!?".contains(last) ? String(raw[1].dropLast()) : raw[1]), Host.of(u)?.contains(".") == true else { return nil }
        self = .open(u)
    }
}
