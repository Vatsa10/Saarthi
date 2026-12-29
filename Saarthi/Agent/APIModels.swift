import Foundation

/// Any JSON value. Always encoded with sorted keys so request bytes are stable for the prompt cache.
enum JSONValue: Codable, Equatable {
    case null, bool(Bool), int(Int), double(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    static func parse(_ data: Data) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: data) }

    var data: Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)) ?? Data("null".utf8)
    }
    var text: String { String(decoding: data, as: UTF8.self) }

    subscript(key: String) -> JSONValue? {
        get { if case .object(let o) = self { return o[key] } else { return nil } }
        set { if case .object(var o) = self { o[key] = newValue; self = .object(o) } }
    }
    var string: String? { if case .string(let v) = self { return v } else { return nil } }
    var bool: Bool? { if case .bool(let v) = self { return v } else { return nil } }
    var int: Int? {
        switch self {
        case .int(let v): return v
        case .double(let v): return Int(exactly: v.rounded())
        default: return nil
        }
    }
    var double: Double? {
        switch self {
        case .int(let v): return Double(v)
        case .double(let v): return v
        default: return nil
        }
    }
    var array: [JSONValue]? { if case .array(let v) = self { return v } else { return nil } }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral v: String) { self = .string(v) }
    init(integerLiteral v: Int) { self = .int(v) }
    init(booleanLiteral v: Bool) { self = .bool(v) }
    init(arrayLiteral v: JSONValue...) { self = .array(v) }
    init(dictionaryLiteral v: (String, JSONValue)...) { self = .object(Dictionary(v, uniquingKeysWith: { $1 })) }
}

struct ToolCall: Equatable {
    var id: String
    var name: String
    var input: JSONValue
}

struct ToolResult: Equatable {
    var id: String
    var isError = false
    var content: [Block]
    /// One-line stand-in used when the result is compacted, for example `[earlier read_page of <url> removed]`.
    var stub: String

    var text: String { content.compactMap { if case .text(let t) = $0 { return t } else { return nil } }.joined(separator: "\n") }
}

enum Block: Equatable {
    case text(String)
    case image(base64: String)
    case toolUse(ToolCall)
    case toolResult(ToolResult)
    /// Thinking blocks and any block type this build does not know. Sent back exactly as received.
    case raw(JSONValue)

    var isThinking: Bool {
        if case .raw(let v) = self { return ["thinking", "redacted_thinking"].contains(v["type"]?.string) }
        return false
    }

    var json: JSONValue {
        switch self {
        case .text(let t): return ["type": "text", "text": .string(t)]
        case .image(let b): return ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": .string(b)]]
        case .toolUse(let c): return ["type": "tool_use", "id": .string(c.id), "name": .string(c.name), "input": c.input]
        case .toolResult(let r):
            var o: JSONValue = ["type": "tool_result", "tool_use_id": .string(r.id), "content": .array(r.content.map(\.json))]
            if r.isError { o["is_error"] = true }
            return o
        case .raw(let v): return v
        }
    }
}

struct Message: Equatable {
    enum Role: String, Codable { case user, assistant }
    var role: Role
    var content: [Block]
}

struct Usage: Equatable, Codable {
    var input = 0, cacheWrite = 0, cacheRead = 0, output = 0
    /// What counts toward the budget of a task. Text read again from the cache costs a twentieth, so it counts as a twentieth.
    var charged: Int { total - cacheRead + cacheRead / 20 }
    var prompt: Int { input + cacheWrite + cacheRead }
    var total: Int { prompt + output }

    init() {}
    init(_ v: JSONValue?) { merge(v) }
    /// `message_delta` repeats some counters with their final values.
    mutating func merge(_ v: JSONValue?) {
        input = v?["input_tokens"]?.int ?? input
        cacheWrite = v?["cache_creation_input_tokens"]?.int ?? cacheWrite
        cacheRead = v?["cache_read_input_tokens"]?.int ?? cacheRead
        output = v?["output_tokens"]?.int ?? output
    }
    static func + (a: Usage, b: Usage) -> Usage {
        var u = a
        u.input += b.input; u.cacheWrite += b.cacheWrite; u.cacheRead += b.cacheRead; u.output += b.output
        return u
    }
}

struct APIResponse: Equatable {
    var content: [Block]
    var stopReason: String
    var usage: Usage
}

enum APIError: Error, Equatable {
    case keyRejected
    case badRequest(String)
    case contextTooLong
    /// Earlier thinking no longer matches the conversation; drop it and retry.
    case staleThinking
    case transient(String)
    /// The model has no capacity right now, or the rate limit is reached. Seconds from `retry-after`, when given.
    case overloaded(String, retryAfter: Double? = nil)

    var message: String {
        switch self {
        case .keyRejected: return "API key rejected"
        case .badRequest(let m): return m
        case .contextTooLong: return "The conversation is too long for the model."
        case .staleThinking: return "The saved conversation no longer matches the model's earlier reasoning."
        case .transient(let m), .overloaded(let m, _): return m
        }
    }
}

enum RequestBuilder {
    /// Set by debug runs that compare settings; nil leaves the choice to the API.
    static var effort: String?
    /// Debug runs set this with -oneCall 1, to compare one tool call in each reply with several.
    static var oneCall = false

    static func body(model: String, system: String, tools: [JSONValue], messages: [Message], answerOnly: Bool = false) -> JSONValue {
        let ephemeral: JSONValue = ["type": "ephemeral"]
        var tools = tools
        if !tools.isEmpty { tools[tools.count - 1]["cache_control"] = ephemeral }
        var out: [JSONValue] = messages.map { ["role": .string($0.role.rawValue), "content": .array($0.content.map(\.json))] }
        if let i = messages.lastIndex(where: { $0.role == .user }), var blocks = out[i]["content"]?.array, !blocks.isEmpty {
            blocks[blocks.count - 1]["cache_control"] = ephemeral
            out[i]["content"] = .array(blocks)
        }
        var b: JSONValue = [
            "model": .string(model),
            "max_tokens": 8192,
            "stream": true,
            "system": [["type": "text", "text": .string(system), "cache_control": ephemeral]],
            "tool_choice": ["type": answerOnly ? "none" : "auto"],
            "tools": .array(tools),
            "messages": .array(out)
        ]
        if oneCall, !answerOnly { b["tool_choice"] = ["type": "auto", "disable_parallel_tool_use": true] }
        if let effort { b["output_config"] = ["effort": .string(effort)] }
        return b
    }

    /// One request without tools or streaming, used by `find` and by the context summary.
    static func plain(model: String, system: String, user: String, maxTokens: Int, thinking: Bool) -> JSONValue {
        var b: JSONValue = [
            "model": .string(model), "max_tokens": .int(maxTokens), "stream": false,
            "system": [["type": "text", "text": .string(system)]],
            "messages": [["role": "user", "content": .string(user)]]
        ]
        if !thinking { b["thinking"] = ["type": "disabled"] }
        return b
    }
}
