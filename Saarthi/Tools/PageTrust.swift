import Foundation

/// How far the page the model read still holds while the calls of one reply run in order.
/// The idea comes from stardive's `ScreenTrust`; see NOTICE.
enum PageTrust: Equatable {
    /// The page is as the model read it.
    case asRead
    /// Fields were filled. Refs still name the same controls, but coordinates may be off.
    case focusOnly
    /// A press changed something on this page, but it is still the same document. A control that says
    /// the same as before may be pressed; the executor checks that.
    case samePage
    /// Nothing the model read can be relied on.
    case unknown

    /// Calls that only look, and so rely on nothing the model read before.
    static func looks(_ c: ToolCall) -> Bool {
        switch c.name {
        case "read_page", "get_page_text", "find", "tabs_context", "phone_look", "phone_wait": return true
        case "computer": return ["screenshot", "zoom", "wait"].contains(c.input["action"]?.string ?? "")
        default: return false
        }
    }

    /// Calls that name everything they need, or can do no harm: a full address, or scrolling.
    static func standsAlone(_ c: ToolCall) -> Bool {
        if c.name == "navigate" { return !["back", "forward"].contains(c.input["url"]?.string ?? "back") }
        return c.name == "computer" && c.input["action"]?.string == "scroll"
    }

    func permits(_ c: ToolCall) -> Bool {
        if self == .asRead || Self.looks(c) || Self.standsAlone(c) { return true }
        // Moving a selection or a figure step by step. Never Enter, which presses something.
        if self == .samePage, c.name == "computer", c.input["action"]?.string == "key" { return c.input["text"]?.string?.hasPrefix("Arrow") == true }
        guard self == .focusOnly else { return false }
        if c.name == "form_input" { return true }
        guard c.name == "computer" else { return false }
        switch c.input["action"]?.string {
        case "type", "key": return true
        // The button that submits what was filled in. A ref finds its control or fails.
        case "left_click": return c.input["ref"] != nil
        default: return false
        }
    }

    /// `moved`: the document or address changed. `focused`: the click landed in a text field, checkbox or radio button.
    func after(_ c: ToolCall, moved: Bool, focused: Bool) -> PageTrust {
        if Self.looks(c) { return self }
        if moved { return .unknown }
        if ["form_input", "fill_phone"].contains(c.name) { return .focusOnly }
        guard c.name == "computer" else { return .unknown }
        switch c.input["action"]?.string {
        case "type": return .focusOnly
        case "left_click": return focused ? .focusOnly : .samePage
        case "key": return .samePage
        default: return .unknown
        }
    }
}
