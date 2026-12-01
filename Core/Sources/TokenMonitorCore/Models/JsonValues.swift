import Foundation

/// A parsed JSON value, shaped like kotlinx.serialization's `JsonElement` so the tolerant
/// field readers below behave like the Android core's `JsonValues.kt`.
///
/// Numbers and booleans keep their literal text (`content` in kotlinx terms), so a field
/// that should be a string but holds `1.50` reads back as `"1.50"`, exactly like Android.
enum JSONValue: Sendable, Equatable {
    case object(JSONObject)
    case array([JSONValue])
    /// A quoted string (kotlinx `JsonPrimitive` with `isString == true`).
    case string(String)
    /// An unquoted number, `true` or `false`, with its literal text.
    case literal(String)
    case null

    /// Parses `text` as one JSON document. Throws `JSONParseError` when it is not valid JSON.
    static func parse(_ text: String) throws -> JSONValue {
        var parser = JSONParser(bytes: Array(text.utf8))
        return try parser.document()
    }
}

/// A JSON object that keeps its keys in document order, like kotlinx's `JsonObject`
/// (a `LinkedHashMap`): a repeated key keeps its first position and takes the last value.
/// The order matters where Android sums floating-point values in key order.
struct JSONObject: Sendable, Equatable {
    private(set) var keys: [String] = []
    private var storage: [String: JSONValue] = [:]

    subscript(key: String) -> JSONValue? { storage[key] }

    mutating func set(_ key: String, _ value: JSONValue) {
        if storage.updateValue(value, forKey: key) == nil {
            keys.append(key)
        }
    }

    /// The entries in document order.
    var entries: [(key: String, value: JSONValue)] {
        keys.map { ($0, storage[$0] ?? .null) }
    }

    func child(_ name: String) -> JSONObject? { self[name].asObject }

    func text(_ name: String) -> String { self[name].asText }
}

/// The body is not valid JSON.
struct JSONParseError: Error, Equatable {
    let offset: Int
}

// MARK: - Tolerant readers (port of JsonValues.kt)

extension Optional where Wrapped == JSONValue {
    /// kotlinx `JsonPrimitive.content`; nil for objects, arrays and missing values.
    /// `null` reads as the text "null", as in kotlinx.
    var primitiveContent: String? {
        switch self {
        case .string(let text)?: return text
        case .literal(let raw)?: return raw
        case .null?: return "null"
        default: return nil
        }
    }

    /// kotlinx `contentOrNull`: like `primitiveContent`, but nil for JSON null.
    var contentOrNull: String? {
        if case .null? = self { return nil }
        return primitiveContent
    }

    private var unquotedContent: String? {
        switch self {
        case .literal(let raw)?: return raw
        case .null?: return "null"
        default: return nil
        }
    }

    var asObject: JSONObject? {
        if case .object(let fields)? = self { return fields }
        return nil
    }

    var asArray: [JSONValue]? {
        if case .array(let items)? = self { return items }
        return nil
    }

    /// Whole number of a numeric field; 0 for strings, booleans, null, non-finite or missing.
    /// Fractions truncate toward zero, as Kotlin's `Double.toLong()` does.
    var asLong: Int {
        guard let content = unquotedContent else { return 0 }
        if let exact = Int(content) { return exact }
        guard let value = Double(content), value.isFinite else { return 0 }
        return ModelsCompat.toLong(value)
    }

    /// Finite numeric value, or nil for strings, booleans, null, non-finite or missing.
    var asDoubleOrNull: Double? {
        guard let content = unquotedContent, let value = Double(content), value.isFinite else { return nil }
        return value
    }

    /// kotlinx `booleanOrNull`: the primitive's text must be `true` or `false`, ignoring
    /// case (kotlinx compares with `equals(ignoreCase = true)`). Like Android, this also
    /// accepts strings such as "true" and "False".
    var asBooleanOrNull: Bool? {
        guard let content = primitiveContent else { return nil }
        if ModelsCompat.equalsIgnoreCase(content, "true") { return true }
        if ModelsCompat.equalsIgnoreCase(content, "false") { return false }
        return nil
    }

    /// The primitive's text, or "" for objects, arrays and missing values.
    var asText: String { primitiveContent ?? "" }
}

// MARK: - Parser

/// An RFC 8259 parser with kotlinx's leniencies: a duplicate key takes the last value,
/// and unescaped control characters inside strings are kept rather than rejected.
/// Number literals are kept as text.
private struct JSONParser {
    let bytes: [UInt8]
    var index = 0
    var depth = 0

    /// Deeper nesting is rejected instead of risking the stack.
    static let maxDepth = 512

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func document() throws -> JSONValue {
        skipWhitespace()
        let value = try parseValue()
        skipWhitespace()
        guard index == bytes.count else { throw fail() }
        return value
    }

    private func fail() -> JSONParseError { JSONParseError(offset: index) }

    private var current: UInt8? { index < bytes.count ? bytes[index] : nil }

    private mutating func skipWhitespace() {
        while let byte = current, byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D {
            index += 1
        }
    }

    private mutating func parseValue() throws -> JSONValue {
        guard let byte = current else { throw fail() }
        switch byte {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): try expectWord("true"); return .literal("true")
        case UInt8(ascii: "f"): try expectWord("false"); return .literal("false")
        case UInt8(ascii: "n"): try expectWord("null"); return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return .literal(try parseNumber())
        default: throw fail()
        }
    }

    private mutating func expectWord(_ word: String) throws {
        for expected in word.utf8 {
            guard current == expected else { throw fail() }
            index += 1
        }
    }

    private mutating func enter() throws {
        depth += 1
        if depth > Self.maxDepth { throw fail() }
    }

    private mutating func parseObject() throws -> JSONValue {
        try enter()
        defer { depth -= 1 }
        index += 1
        var fields = JSONObject()
        skipWhitespace()
        if current == UInt8(ascii: "}") {
            index += 1
            return .object(fields)
        }
        while true {
            skipWhitespace()
            guard current == UInt8(ascii: "\"") else { throw fail() }
            let key = try parseString()
            skipWhitespace()
            guard current == UInt8(ascii: ":") else { throw fail() }
            index += 1
            skipWhitespace()
            fields.set(key, try parseValue())
            skipWhitespace()
            switch current {
            case UInt8(ascii: ",")?: index += 1
            case UInt8(ascii: "}")?: index += 1; return .object(fields)
            default: throw fail()
            }
        }
    }

    private mutating func parseArray() throws -> JSONValue {
        try enter()
        defer { depth -= 1 }
        index += 1
        var items: [JSONValue] = []
        skipWhitespace()
        if current == UInt8(ascii: "]") {
            index += 1
            return .array(items)
        }
        while true {
            skipWhitespace()
            items.append(try parseValue())
            skipWhitespace()
            switch current {
            case UInt8(ascii: ",")?: index += 1
            case UInt8(ascii: "]")?: index += 1; return .array(items)
            default: throw fail()
            }
        }
    }

    private mutating func parseString() throws -> String {
        index += 1 // opening quote
        var utf8: [UInt8] = []
        while true {
            guard let byte = current else { throw fail() }
            index += 1
            switch byte {
            case UInt8(ascii: "\""):
                return String(decoding: utf8, as: UTF8.self)
            case UInt8(ascii: "\\"):
                guard let escape = current else { throw fail() }
                index += 1
                switch escape {
                case UInt8(ascii: "\""): utf8.append(0x22)
                case UInt8(ascii: "\\"): utf8.append(0x5C)
                case UInt8(ascii: "/"): utf8.append(0x2F)
                case UInt8(ascii: "b"): utf8.append(0x08)
                case UInt8(ascii: "f"): utf8.append(0x0C)
                case UInt8(ascii: "n"): utf8.append(0x0A)
                case UInt8(ascii: "r"): utf8.append(0x0D)
                case UInt8(ascii: "t"): utf8.append(0x09)
                case UInt8(ascii: "u"): utf8.append(contentsOf: try unicodeEscape())
                default: throw fail()
                }
            default:
                utf8.append(byte)
            }
        }
    }

    /// Decodes the `XXXX` after `\u`, joining a surrogate pair written as two escapes.
    /// A lone surrogate becomes U+FFFD (Swift strings cannot hold one).
    private mutating func unicodeEscape() throws -> [UInt8] {
        let unit = try hex4()
        var scalar: Unicode.Scalar?
        if (0xD800...0xDBFF).contains(unit) {
            let save = index
            if current == UInt8(ascii: "\\"), index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "u") {
                index += 2
                let low = try hex4()
                if (0xDC00...0xDFFF).contains(low) {
                    scalar = Unicode.Scalar(0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00))
                } else {
                    index = save
                }
            }
        } else {
            scalar = Unicode.Scalar(unit)
        }
        return Array(String(Character(scalar ?? "\u{FFFD}")).utf8)
    }

    private mutating func hex4() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let byte = current else { throw fail() }
            let digit: UInt32
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = UInt32(byte - UInt8(ascii: "0"))
            case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = UInt32(byte - UInt8(ascii: "a") + 10)
            case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = UInt32(byte - UInt8(ascii: "A") + 10)
            default: throw fail()
            }
            value = value * 16 + digit
            index += 1
        }
        return value
    }

    private mutating func parseNumber() throws -> String {
        let start = index
        if current == UInt8(ascii: "-") { index += 1 }
        guard let first = current, isDigit(first) else { throw fail() }
        if first == UInt8(ascii: "0") {
            index += 1
        } else {
            skipDigits()
        }
        if current == UInt8(ascii: ".") {
            index += 1
            guard let next = current, isDigit(next) else { throw fail() }
            skipDigits()
        }
        if current == UInt8(ascii: "e") || current == UInt8(ascii: "E") {
            index += 1
            if current == UInt8(ascii: "+") || current == UInt8(ascii: "-") { index += 1 }
            guard let next = current, isDigit(next) else { throw fail() }
            skipDigits()
        }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    private func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }

    private mutating func skipDigits() {
        while let byte = current, isDigit(byte) { index += 1 }
    }
}
