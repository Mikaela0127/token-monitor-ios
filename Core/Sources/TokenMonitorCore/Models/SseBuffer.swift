import Foundation

public struct SseEvent: Sendable, Hashable {
    public var event: String
    public var data: String

    public init(event: String, data: String) {
        self.event = event
        self.data = data
    }
}

/// Assembles server-sent events from text chunks as they arrive. Comments (heartbeats)
/// and blocks without data are dropped; fields other than `event` and `data` are ignored.
///
/// Works on Unicode scalars, not grapheme clusters, so a combining mark after `:` or a
/// space cannot hide the separator (Android works on UTF-16 code units).
public struct SseBuffer: Sendable {
    private var pending: [Unicode.Scalar] = []

    public init() {}

    /// Adds `text` and returns the events it completed, in order.
    public mutating func append(_ text: String) -> [SseEvent] {
        // Like Android: CRLF and lone CR become LF, chunk by chunk.
        let scalars = Array(text.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\r" {
                pending.append("\n")
                if index + 1 < scalars.count && scalars[index + 1] == "\n" { index += 1 }
            } else {
                pending.append(scalar)
            }
            index += 1
        }
        var events: [SseEvent] = []
        var start = 0
        var cursor = 0
        while cursor + 1 < pending.count {
            if pending[cursor] == "\n" && pending[cursor + 1] == "\n" {
                if let event = parseBlock(pending[start..<cursor]) { events.append(event) }
                start = cursor + 2
                cursor = start
            } else {
                cursor += 1
            }
        }
        pending.removeFirst(start)
        return events
    }

    private func parseBlock(_ block: ArraySlice<Unicode.Scalar>) -> SseEvent? {
        var event = "message"
        var data = String.UnicodeScalarView()
        var dataLines = 0
        for line in block.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty || line.first == ":" { continue }
            let field: ArraySlice<Unicode.Scalar>
            var value: ArraySlice<Unicode.Scalar>
            if let colon = line.firstIndex(of: ":") {
                field = line[..<colon]
                value = line[(colon + 1)...]
            } else {
                field = line
                value = []
            }
            if value.first == " " { value = value.dropFirst() }
            switch String(String.UnicodeScalarView(field)) {
            case "event":
                event = String(String.UnicodeScalarView(value))
            case "data":
                if dataLines > 0 { data.append("\n") }
                data.append(contentsOf: value)
                dataLines += 1
            default:
                break
            }
        }
        if dataLines == 0 { return nil }
        return SseEvent(event: event, data: String(data))
    }
}
