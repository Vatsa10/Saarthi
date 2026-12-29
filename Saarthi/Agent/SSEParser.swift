import Foundation

enum StreamEvent: Equatable {
    case messageStart(Usage)
    case blockStart(index: Int, block: JSONValue)
    case textDelta(index: Int, String)
    case jsonDelta(index: Int, String)
    case thinkingDelta(index: Int, String)
    case signatureDelta(index: Int, String)
    case blockStop(index: Int)
    case messageDelta(stopReason: String?, usage: JSONValue?)
    case messageStop
    case error(type: String, message: String)
}

/// Turns raw bytes into events. Each `data:` line is one complete JSON event; blank-line framing is not needed.
struct SSEParser {
    private var buffer = Data()

    mutating func feed(_ data: Data) -> [StreamEvent] {
        buffer.append(data)
        var events: [StreamEvent] = []
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            if let e = Self.event(line) { events.append(e) }
            buffer = Data(buffer[buffer.index(after: nl)...])
        }
        return events
    }

    /// The last line may arrive without a newline.
    mutating func finish() -> [StreamEvent] {
        defer { buffer = Data() }
        return Self.event(buffer[...]).map { [$0] } ?? []
    }

    private static func event(_ line: Data) -> StreamEvent? {
        let prefix = Data("data:".utf8)
        guard line.starts(with: prefix), let v = try? JSONValue.parse(Data(line.dropFirst(prefix.count))) else { return nil }
        let i = v["index"]?.int ?? 0
        switch v["type"]?.string {
        case "message_start": return .messageStart(Usage(v["message"]?["usage"]))
        case "content_block_start": return v["content_block"].map { .blockStart(index: i, block: $0) }
        case "content_block_delta":
            let d = v["delta"]
            switch d?["type"]?.string {
            case "text_delta": return .textDelta(index: i, d?["text"]?.string ?? "")
            case "input_json_delta": return .jsonDelta(index: i, d?["partial_json"]?.string ?? "")
            case "thinking_delta": return .thinkingDelta(index: i, d?["thinking"]?.string ?? "")
            case "signature_delta": return .signatureDelta(index: i, d?["signature"]?.string ?? "")
            default: return nil
            }
        case "content_block_stop": return .blockStop(index: i)
        case "message_delta": return .messageDelta(stopReason: v["delta"]?["stop_reason"]?.string, usage: v["usage"])
        case "message_stop": return .messageStop
        case "error": return .error(type: v["error"]?["type"]?.string ?? "error", message: v["error"]?["message"]?.string ?? "Unknown error")
        default: return nil
        }
    }
}

/// Collects stream events into the finished message.
struct ResponseAccumulator {
    private struct Partial { var block: JSONValue; var json = ""; var done = false }
    private var parts: [Int: Partial] = [:]
    private(set) var usage = Usage()
    private(set) var stopReason: String?
    private(set) var finished = false

    mutating func apply(_ event: StreamEvent) throws {
        func append(_ i: Int, _ key: String, _ s: String) {
            let old = parts[i]?.block[key]?.string ?? ""
            parts[i]?.block[key] = .string(old + s)
        }
        switch event {
        case .messageStart(let u): usage = u
        case .blockStart(let i, let b): parts[i] = Partial(block: b)
        case .textDelta(let i, let s): append(i, "text", s)
        case .thinkingDelta(let i, let s): append(i, "thinking", s)
        case .signatureDelta(let i, let s): append(i, "signature", s)
        case .jsonDelta(let i, let s): parts[i]?.json += s
        case .blockStop(let i): parts[i]?.done = true
        case .messageDelta(let r, let u): stopReason = r ?? stopReason; usage.merge(u)
        case .messageStop: finished = true
        case .error(let type, let message):
            if ["overloaded_error", "rate_limit_error"].contains(type) { throw APIError.overloaded(message) }
            if ["api_error", "timeout_error"].contains(type) { throw APIError.transient(message) }
            throw APIError.badRequest(message)
        }
    }

    /// Blocks in order. A tool call or thinking block that was cut off is left out.
    var response: APIResponse {
        let blocks: [Block] = parts.sorted { $0.key < $1.key }.compactMap { _, p in
            switch p.block["type"]?.string {
            case "text":
                let t = p.block["text"]?.string ?? ""
                return t.isEmpty ? nil : .text(t)
            case "tool_use":
                guard p.done, let id = p.block["id"]?.string, let name = p.block["name"]?.string else { return nil }
                let input = p.json.isEmpty ? (p.block["input"] ?? .object([:])) : try? JSONValue.parse(Data(p.json.utf8))
                guard let input, case .object = input else { return nil }
                return .toolUse(ToolCall(id: id, name: name, input: input))
            default:
                return p.done ? .raw(p.block) : nil
            }
        }
        return APIResponse(content: blocks, stopReason: stopReason ?? "end_turn", usage: usage)
    }
}
