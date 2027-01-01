import Foundation

enum ToolCatalog {
    private static let tabId: JSONValue = ["type": "integer", "description": "Tab to use. Default: your active tab."]
    private static func string(_ d: String) -> JSONValue { ["type": "string", "description": .string(d)] }
    private static func lookFor(_ d: String) -> JSONValue { ["type": "array", "items": ["type": "string"], "description": .string(d + " Give each word as a page would write it, such as \"weight\" or \"jack\".")] }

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
            tool("fill_phone", "Put the user's own mobile number into a phone number field, for a sign-in or order the task needs. The app holds the number, asks the user first and does not tell it to you. It has no country code.",
                 ["ref": string("Ref of the phone number field.")], required: ["ref"]),
            tool("wait_for_code", "Wait while the user puts a one-time code into the page. Call it as soon as the page shows the code field, instead of ending your turn. You never see the code.",
                 ["ref": string("Ref of the code field, or of the first box of it.")], required: ["ref"]),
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
                  "accept_dialog": string("For left_click only, after the page's question was cancelled: its exact text, to answer OK this time. The user is asked first."),
                  "duration": ["type": "number", "description": "Seconds for wait, at most 10, or for long_press, at most 8. Every action already waits until the page is quiet, so use wait only when the page still shows that it is loading."]], required: ["action"]),
            tool("get_page_text", "Get the title, URL and main text of the page. Best for reading articles and results. Also reads a PDF that the tab shows.",
                 ["max_chars": ["type": "integer", "description": "Default 12000."],
                  "look_for": lookFor("Return only the lines around these words."),
                  "only_new": ["type": "boolean", "description": "Return only what is new since your last reading of this page, for example after a list has loaded more."]]),
            tool("tabs_context", "List your tabs with id, title, URL and which one is active.", [:], tab: false),
            tool("tabs_create", "Open a new tab. It becomes your active tab.", ["url": string("Page to load; blank when omitted.")], tab: false),
            tool("open_pages", "Open several pages at the same time, each in its own new tab, and get the text of all of them. Use it to compare sites, dates or routes, or to read several results.",
                 ["urls": ["type": "array", "items": ["type": "string"], "description": "Two to five addresses, at most two of one site."],
                  "max_chars": ["type": "integer", "description": "Text per page, default 6000."],
                  "look_for": lookFor("To check facts on each page: return only the lines around these words and close the pages again.")], required: ["urls"], tab: false),
            tool("update_plan", "Show the user a plan with the sites you will visit and your approach. Approval grants access to those sites for this chat.",
                 ["domains": ["type": "array", "items": ["type": "string"], "description": "Host names you will visit."],
                  "approach": ["type": "array", "items": ["type": "string"], "description": "Short steps."]], required: ["domains", "approach"], tab: false)
        ]
        t += own
        if javascript {
            t.append(tool("javascript_tool", "Run JavaScript in the page, with access to its DOM, variables and functions, and get the value back as JSON. Give one expression, or statements with return; await works; it must end in 10 seconds. The user approves the code first, so use it only for what the other tools cannot read or do. Never read cookies, storage or passwords with it.",
                          ["code": string("The code.")], required: ["code"]))
        }
        return t
    }

    /// The tools of a Hands chat.
    static let hands: [JSONValue] = [
        tool("phone_look", "List what is on the screen: the app in front, whether the keyboard is up, and every element with its number, kind, name and centre in points.",
             ["image": ["type": "boolean", "description": "Also return a picture of the screen, one pixel per point. Default false."]], tab: false),
        tool("phone_tap", "Tap an element by its number in the newest list, or a point. Returns the new list.",
             ["n": ["type": "integer", "description": "Number in the newest list."],
              "x": ["type": "number", "description": "Points from the left, only when no listed element fits."], "y": ["type": "number", "description": "Points from the top."]], tab: false),
        tool("phone_type", "Type into the text field you tapped last. Existing text stays; an address field that was just tapped is replaced.",
             ["text": string("One line of text."), "submit": ["type": "boolean", "description": "Press the Return, Go or Search key afterwards. Default false."]], required: ["text"], tab: false),
        tool("phone_swipe", "Move a finger over the screen by about one page. up shows what is further down.",
             ["direction": ["type": "string", "enum": ["up", "down", "left", "right"]]], required: ["direction"], tab: false),
        tool("phone_open_app", "Open one of the allowed apps and list its screen.", ["name": string("Name of the app, such as Safari.")], required: ["name"], tab: false),
        tool("phone_home", "Go to the Home Screen.", [:], tab: false),
        tool("phone_wait", "Wait for something that is loading.", ["seconds": ["type": "number", "description": "At most 10, default 2."]], tab: false)
    ] + own

    /// Tools that only touch the task's own state.
    private static let own: [JSONValue] = [
            tool("todo_write", "Replace your task list. Write it first for any task with three or more steps, and keep it current. The user sees it as a checklist.",
                 ["items": ["type": "array", "items": ["type": "object", "required": ["id", "text", "status"], "properties": [
                    "id": ["type": "string"], "text": ["type": "string"],
                    "status": ["type": "string", "enum": ["pending", "in_progress", "done", "blocked"]],
                    "reason": ["type": "string", "description": "Why the item is blocked."]]]]], required: ["items"], tab: false),
            tool("note_save", "Save a finding you will need later, word for word, with its source. Notes survive when old page contents are dropped.",
                 ["title": string("Short label."), "content": string("The facts: names, numbers, dates, links."), "url": string("Page it came from. Default: the current page.")],
                 required: ["title", "content"], tab: false),
            tool("notes_read", "Read back all saved notes.", [:], tab: false),
            tool("calculate", "Exact arithmetic. Use it for every total, difference or average of more than two numbers, instead of working it out yourself. Returns the result and how many numbers went in, so you can check that none is missing.",
                 ["expression": string("Numbers, + - * / and brackets, such as 249 + 1,310.50 + 99. No currency signs.")], required: ["expression"], tab: false)
    ]
}
