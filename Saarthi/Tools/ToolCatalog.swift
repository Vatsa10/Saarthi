import Foundation

enum ToolCatalog {
    private static let tabId: JSONValue = ["type": "integer", "description": "Tab to use. Default: your active tab."]
    private static func string(_ d: String) -> JSONValue { ["type": "string", "description": .string(d)] }

    private static func tool(_ name: String, _ description: String, _ properties: [String: JSONValue], required: [JSONValue] = [], tab: Bool = true) -> JSONValue {
        var p = properties
        if tab { p["tabId"] = tabId }
        return ["name": .string(name), "description": .string(description),
                "input_schema": ["type": "object", "properties": .object(p), "required": .array(required)]]
    }

    static func tools(javascript: Bool) -> [JSONValue] {
        var t = [
            tool("navigate", "Load a URL in the tab, or go back or forward in its history. Returns the final URL and title.",
                 ["url": string("A URL, or \"back\" or \"forward\". https:// is added when the scheme is missing.")], required: ["url"]),
            tool("read_page", "Read the page as an accessibility tree, one line per element. Interactive elements carry a ref such as ref_12 for use with other tools.",
                 ["filter": ["type": "string", "enum": ["interactive", "all"], "description": "interactive (default) lists controls, landmarks and headings; all adds static text."],
                  "depth": ["type": "integer", "description": "Maximum tree depth, default 15."],
                  "ref_id": string("Read only the subtree of this ref."),
                  "max_chars": ["type": "integer", "description": "The tree is cut at this size, default 20000."]]),
            tool("find", "Find elements by description, for example \"search field\" or \"add to cart button for the blue shirt\". Returns up to 20 refs, best match first.",
                 ["query": string("What to look for.")], required: ["query"]),
            tool("form_input", "Set the value of a form control by ref: text field, select, checkbox or radio. Replaces the current value.",
                 ["ref": string("Ref of the control."),
                  "value": ["type": ["string", "boolean"], "description": "Text, an option label, or true/false for a checkbox or radio."]], required: ["ref", "value"]),
            tool("computer", "Pointer, keyboard, scroll and screenshot actions. Coordinates are pixels of the most recent screenshot of the tab. Prefer ref over coordinate.",
                 ["action": ["type": "string", "enum": ["left_click", "double_click", "long_press", "drag", "type", "key", "scroll", "scroll_to", "wait", "screenshot", "zoom"],
                             "description": "type inserts text into the focused field, so click it first. scroll_to brings ref into view. zoom returns an enlarged crop around coordinate. drag goes from ref or coordinate to to_ref or to_coordinate. long_press holds for duration."],
                  "ref": string("Target element."),
                  "coordinate": ["type": "array", "items": ["type": "number"], "description": "[x, y] in screenshot pixels."],
                  "to_ref": string("Where a drag ends."),
                  "to_coordinate": ["type": "array", "items": ["type": "number"], "description": "Where a drag ends, [x, y] in screenshot pixels."],
                  "text": string("Text for type; for key one of Enter, Escape, Tab, Backspace, ArrowUp, ArrowDown, ArrowLeft, ArrowRight, or a combination such as Control+Shift+K."),
                  "scroll_direction": ["type": "string", "enum": ["up", "down", "left", "right"]],
                  "scroll_amount": ["type": "number", "description": "Fraction of the viewport, default 0.8."],
                  "duration": ["type": "number", "description": "Seconds for wait, at most 10, or for long_press, at most 8."]], required: ["action"]),
            tool("get_page_text", "Get the title, URL and main text of the page. Best for reading articles and results.",
                 ["max_chars": ["type": "integer", "description": "Default 12000."]]),
            tool("tabs_context", "List your tabs with id, title, URL and which one is active.", [:], tab: false),
            tool("tabs_create", "Open a new tab. It becomes your active tab.", ["url": string("Page to load; blank when omitted.")], tab: false),
            tool("open_pages", "Open several pages at the same time, each in its own new tab, and get the text of all of them. Use it to compare sites, dates or routes, or to read several results.",
                 ["urls": ["type": "array", "items": ["type": "string"], "description": "Two to five addresses, at most two of one site."],
                  "max_chars": ["type": "integer", "description": "Text per page, default 6000."]], required: ["urls"], tab: false),
            tool("update_plan", "Show the user a plan with the sites you will visit and your approach. Approval grants access to those sites for this chat.",
                 ["domains": ["type": "array", "items": ["type": "string"], "description": "Host names you will visit."],
                  "approach": ["type": "array", "items": ["type": "string"], "description": "Short steps."]], required: ["domains", "approach"], tab: false)
        ]
        t += [
            tool("todo_write", "Replace your task list. Write it first for any task with three or more steps, and keep it current. The user sees it as a checklist.",
                 ["items": ["type": "array", "items": ["type": "object", "required": ["id", "text", "status"], "properties": [
                    "id": ["type": "string"], "text": ["type": "string"],
                    "status": ["type": "string", "enum": ["pending", "in_progress", "done", "blocked"]],
                    "reason": ["type": "string", "description": "Why the item is blocked."]]]]], required: ["items"], tab: false),
            tool("note_save", "Save a finding you will need later, word for word, with its source. Notes survive when old page contents are dropped.",
                 ["title": string("Short label."), "content": string("The facts: names, numbers, dates, links."), "url": string("Page it came from. Default: the current page.")],
                 required: ["title", "content"], tab: false),
            tool("notes_read", "Read back all saved notes.", [:], tab: false)
        ]
        if javascript {
            t.append(tool("javascript_tool", "Run JavaScript in the page, with access to its DOM, variables and functions, and get the value back as JSON. Give one expression, or statements with return; await works; it must end in 10 seconds. The user approves the code first, so use it only for what the other tools cannot read or do. Never read cookies, storage or passwords with it.",
                          ["code": string("The code.")], required: ["code"]))
        }
        return t
    }
}
