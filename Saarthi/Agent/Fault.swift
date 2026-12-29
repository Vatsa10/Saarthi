import Foundation

/// A failure the user can act on. The code appears on screen and in docs/TROUBLESHOOTING.md. Never reuse a number.
/// The idea comes from mobile-dive's `FlightFault`; see NOTICE.
struct Fault: Equatable {
    let code: Int
    let message: String
    let steps: [String]

    var label: String { "SA-\(code)" }
    var text: String { "\(message) (\(label))\n" + steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n") }

    // 10-19 key and account
    static let key = Fault(code: 10, message: APIError.keyRejected.message, steps: ["Open Settings and paste a valid API key.", "Send your message again."])
    // 20-29 connection and service
    static func connection(_ m: String) -> Fault { Fault(code: 20, message: m, steps: ["Check the internet connection of this iPhone.", "Send “continue”. Finished steps are kept."]) }
    static func busy(_ m: String) -> Fault { Fault(code: 21, message: m, steps: ["Wait a minute, then send “continue”.", "If it happens often, choose another model in Settings."]) }
    static func rejected(_ m: String) -> Fault { Fault(code: 22, message: m, steps: ["Send “continue” once.", "If it fails again, start a new chat."]) }
    // 30-39 the conversation
    static let tooLong = Fault(code: 30, message: APIError.contextTooLong.message, steps: ["Start a new chat.", "Ask for a smaller part of the task."])
    static let staleThinking = Fault(code: 31, message: APIError.staleThinking.message, steps: ["Start a new chat."])
    static let cutOff = Fault(code: 32, message: "The reply was too long and was cut off.", steps: ["Ask for a shorter answer, or for one part at a time."])
    static let declined = Fault(code: 33, message: "Saarthi declined this request.", steps: ["Say what you want in other words, or start a new chat."])
    // 40-49 the task
    static func repeating(_ what: String) -> Fault {
        Fault(code: 40, message: "Stopped: the same action gave the same result 6 times in a row (\(what)).", steps: ["Look at the page. It may need something only you can do.", "Say what to try next."])
    }
    static func stepLimit(_ n: Int) -> Fault { Fault(code: 41, message: "Step limit of \(n) reached", steps: ["Send “continue” to go on."]) }
    // 50-59 Hands
    static func handsApp(_ name: String) -> Fault { Fault(code: 50, message: "Stopped: \(name) is in front, and it is not on your list of apps for Hands. Nothing was touched there.", steps: ["Go back to the app you want.", "Send “continue”, or add the app under Settings, Hands."]) }
    static let handsLocked = Fault(code: 51, message: "Stopped: the iPhone is locked.", steps: ["Unlock it.", "Send “continue”."])
    static func handsAlert(_ title: String) -> Fault { Fault(code: 52, message: "Stopped: the system asks something\(title.isEmpty ? "" : " (“\(title)”)"). Saarthi never answers such questions.", steps: ["Answer it yourself.", "Send “continue”."]) }
    static func handsRunner(_ m: String) -> Fault { Fault(code: 53, message: "Saarthi Hands does not answer. \(m)", steps: ["Connect the iPhone to your Mac and run tools/start-hands.sh. This is needed after every restart of the iPhone.", "Send “continue”."]) }
    static func handsPairing(_ m: String) -> Fault { Fault(code: 54, message: m, steps: ["Open Settings, Hands, and pair again."]) }
    static let handsAwake = Fault(code: 55, message: "Stopped: another app or a call took the microphone, which keeps Saarthi running in the background.", steps: ["End the call or the recording.", "Send “continue”."])
    static func unexpected(_ m: String) -> Fault { Fault(code: 49, message: m, steps: ["Send “continue” once.", "If it fails again, close and open the app."]) }

    init(code: Int, message: String, steps: [String]) { self.code = code; self.message = message; self.steps = steps }

    init(_ error: Error) {
        if let s = error as? TaskStop { self = s.fault; return }
        guard let e = error as? APIError else { self = .unexpected(error.localizedDescription); return }
        switch e {
        case .keyRejected: self = .key
        case .transient(let m): self = .connection(m)
        case .overloaded(let m, _): self = .busy(m)
        case .badRequest(let m): self = .rejected(m)
        case .contextTooLong: self = .tooLong
        case .staleThinking: self = .staleThinking
        }
    }

    /// One of each, for the test that every code is documented.
    static let all = [key, connection(""), busy(""), rejected(""), tooLong, staleThinking, cutOff, declined, repeating(""), stepLimit(0), handsApp(""), handsLocked, handsAlert(""), handsRunner(""), handsPairing(""), handsAwake, unexpected("")]
}
