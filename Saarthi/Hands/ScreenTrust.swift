import Foundation

/// How far the screen the model saw still holds while the calls of one reply run in order.
/// The rules are those of stardive's `ScreenTrust`; see NOTICE.
enum ScreenTrust: Equatable {
    case asSeen
    /// A text field has focus, but controls may have moved.
    case focusOnly
    case unknown

    func permits(_ tool: String) -> Bool {
        // Opening an app or going home relies on nothing that was on the screen.
        if self == .asSeen || ["phone_look", "phone_wait", "phone_open_app", "phone_home"].contains(tool) { return true }
        return self == .focusOnly && tool == "phone_type"
    }

    /// The trust after a tap. A key of a keypad leaves everything in place.
    static func after(tapAtX x: Double, y: Double, on s: Screen, from held: ScreenTrust) -> ScreenTrust {
        if s.isOnKeypad(x: x, y: y) { return held }
        return s.element(atX: x, y: y)?.isTextInput == true ? .focusOnly : .unknown
    }
}
