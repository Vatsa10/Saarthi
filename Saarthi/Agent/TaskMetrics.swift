import Foundation

/// How fast one task ran. The measures follow stardive's `TaskMetrics`; see NOTICE.
struct TaskMetrics {
    let started = Date()
    /// Seconds from the request to the end of the first action on a page.
    private(set) var firstAction: Double?
    /// Replies of the main model.
    var modelCalls = 0
    /// Actions on pages that did not fail.
    private(set) var actions = 0

    mutating func record(_ call: ToolCall, _ r: ToolResult, now: Date = Date()) {
        guard ["navigate", "tabs_create", "open_pages", "form_input", "computer", "javascript_tool"].contains(call.name), !PageTrust.looks(call), !r.isError else { return }
        actions += 1
        if firstAction == nil { firstAction = now.timeIntervalSince(started) }
    }
}
