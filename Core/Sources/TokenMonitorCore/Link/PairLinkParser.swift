// Port of `parsePairLink`, `displayName` and the query decoding in LinkModels.kt.
//
// Android parses the link with java.net.URI and decodes each query component once with
// java.net.URLDecoder (after turning '+' into "%2B" so it stays a literal plus). This port
// does not use Foundation's URL parsing, which is more lenient than java.net.URI in some
// places and decodes differently in others. It checks the link against a grammar that is
// a strict subset of what java.net.URI accepts for these links, then reproduces the raw
// query split and URLDecoder's single decoding pass.

import Foundation

/// Parses a `tokenmonitor://pair` link. Unknown parameters are ignored and parameter
/// order does not matter; the first of repeated parameters wins. `http`/`https` links are
/// rejected. Version 1 is the only supported version.
///
/// Stricter than Android, which accepts anything java.net.URI parses with that scheme and
/// authority:
/// - the link must be printable ASCII (the hub percent-encodes every value with
///   `encodeURIComponent`); java.net.URI also allows raw non-ASCII characters;
/// - the authority must literally be `pair` (any letter case); Android compares the
///   percent-decoded authority, so `p%61ir` also works there;
/// - no path (`tokenmonitor://pair/?...`) and no fragment (`#...`);
/// - the port must be ASCII digits (see `readPort`), and the host follows `normalizeHost`.
public func parsePairLink(_ raw: String) -> PairLink? {
    let trimmed = ModelsCompat.trim(raw)
    guard !trimmed.isEmpty, let rawQuery = PairLinkSyntax.rawQuery(trimmed) else { return nil }
    let params = PairLinkSyntax.parseQuery(rawQuery)
    if let version = params.first("v"), !version.utf16.elementsEqual("1".utf16) { return nil }
    guard let hubId = normalizeHubId(params.first("id") ?? "") else { return nil }
    let code = ModelsCompat.trim(params.first("code") ?? "")
    guard isPairingCode(code) else { return nil }
    guard let host = normalizeHost(params.first("host") ?? "") else { return nil }
    guard let portText = params.first("port"), case .value(let port) = readPort(ModelsCompat.trim(portText)) else {
        return nil
    }
    let hubName = cleanDisplayName(params.first("name") ?? "") ?? "Token Monitor"
    let candidates = parseCandidateList(params.first("addrs") ?? "", fallbackPort: port)
    return PairLink(hubId: hubId, hubName: hubName, code: code, host: host, port: port, candidates: candidates)
}

/// Decodes a percent-encoded TXT value written with `encodeURIComponent` and bounds it
/// for display. Values are encoded exactly once, so decode once. `+` is a literal plus,
/// never a space.
public func displayName(_ raw: String) -> String? {
    cleanDisplayName(percentDecode(raw))
}

/// One percent-decoding pass that leaves `+` alone: Kotlin's
/// `URLDecoder.decode(raw.replace("+", "%2B"), "UTF-8")`, returning `raw` unchanged when
/// URLDecoder would throw (a truncated or non-hex escape).
///
/// Reproduces URLDecoder's quirks: consecutive escapes are collected and decoded together
/// as UTF-8 with U+FFFD for malformed sequences; the two characters after `%` are read by
/// `Integer.parseInt(_, 16)`, which also takes a leading `-` (so `%-0` is a NUL byte) and
/// any Unicode decimal digit or full-width A-F. The `+` sign form cannot occur because
/// every `+` was replaced first. Unicode digit tables and the exact number of U+FFFD
/// emitted for a malformed sequence follow Swift's runtime, which can differ from the JVM
/// in rare cases; this only affects display text.
func percentDecode(_ raw: String) -> String {
    guard raw.utf16.contains(0x25) else { return raw }
    var units: [UInt16] = []
    units.reserveCapacity(raw.utf16.count)
    for unit in raw.utf16 {
        if unit == 0x2B {
            units.append(contentsOf: [0x25, 0x32, 0x42])
        } else {
            units.append(unit)
        }
    }
    return URLDecoderCompat.decode(units) ?? raw
}

/// Query parameters in document order. Lookups compare keys by UTF-16 code units, as a
/// Kotlin map does, and return the first occurrence (`putIfAbsent`).
struct QueryParams {
    private(set) var entries: [(key: [UInt16], value: String)] = []

    func first(_ name: String) -> String? {
        let wanted = Array(name.utf16)
        return entries.first(where: { $0.key == wanted })?.value
    }

    mutating func append(_ key: String, _ value: String) {
        entries.append((Array(key.utf16), value))
    }
}

enum PairLinkSyntax {
    private static let prefix = Array("tokenmonitor://pair".utf8)

    /// Query characters java.net.URI accepts (RFC 2396 `uric` plus `[` and `]`), without
    /// `%`, which is only allowed as the start of an escape.
    private static let queryBytes: Set<UInt8> = Set(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.!~*'();/?:@&=+$,[]".utf8
    )

    /// The raw query of a well-formed `tokenmonitor://pair[?query]` link ("" when there
    /// is none), or nil when the link does not have exactly that shape.
    static func rawQuery(_ link: String) -> String? {
        let bytes = Array(link.utf8)
        guard bytes.count >= prefix.count,
              bytes.allSatisfy({ $0 > 0x20 && $0 < 0x7F }),
              IPLiteral.asciiLowercased(bytes.prefix(prefix.count)).elementsEqual(prefix)
        else { return nil }
        let rest = bytes[prefix.count...]
        guard let first = rest.first else { return "" }
        // Anything else right after "pair" (a port, user info, a longer name, a path or a
        // fragment) is refused.
        guard first == UInt8(ascii: "?") else { return nil }
        let query = rest.dropFirst()
        return validQuery(query) ? String(decoding: query, as: UTF8.self) : nil
    }

    /// Every byte is a query character or part of a `%` escape with two ASCII hex digits
    /// (java.net.URI throws on any other `%`). A `#` (fragment) is not a query character.
    private static func validQuery(_ query: ArraySlice<UInt8>) -> Bool {
        var i = query.startIndex
        while i < query.endIndex {
            let byte = query[i]
            if byte == UInt8(ascii: "%") {
                guard i + 2 < query.endIndex,
                      IPLiteral.isHexDigit(query[i + 1]), IPLiteral.isHexDigit(query[i + 2])
                else { return false }
                i += 3
                continue
            }
            guard queryBytes.contains(byte) else { return false }
            i += 1
        }
        return true
    }

    /// Splits the raw query on `&`, skips empty parts and decodes each key and value once.
    static func parseQuery(_ rawQuery: String) -> QueryParams {
        var params = QueryParams()
        for part in rawQuery.utf16.split(separator: 0x26, omittingEmptySubsequences: true) {
            let units = Array(part)
            if let separator = units.firstIndex(of: 0x3D) {
                params.append(
                    percentDecode(String(decoding: units[..<separator], as: UTF16.self)),
                    percentDecode(String(decoding: units[(separator + 1)...], as: UTF16.self))
                )
            } else {
                params.append(percentDecode(String(decoding: units, as: UTF16.self)), "")
            }
        }
        return params
    }
}

/// java.net.URLDecoder.decode(s, UTF_8) over UTF-16 code units; nil where it throws.
enum URLDecoderCompat {
    static func decode(_ s: [UInt16]) -> String? {
        var out: [UInt16] = []
        out.reserveCapacity(s.count)
        let n = s.count
        var i = 0
        while i < n {
            var c = s[i]
            switch c {
            case 0x2B: // '+'
                out.append(0x20)
                i += 1
            case 0x25: // '%'
                var bytes: [UInt8] = []
                while i + 2 < n && c == 0x25 {
                    guard let value = parseHexByte(s[i + 1], s[i + 2]) else { return nil }
                    bytes.append(value)
                    i += 3
                    if i < n { c = s[i] }
                }
                if i < n && c == 0x25 { return nil }
                out.append(contentsOf: String(decoding: bytes, as: UTF8.self).utf16)
            default:
                out.append(c)
                i += 1
            }
        }
        return String(decoding: out, as: UTF16.self)
    }

    /// `Integer.parseInt` of two characters in radix 16; nil where it throws or where the
    /// value is negative (URLDecoder rejects it).
    private static func parseHexByte(_ a: UInt16, _ b: UInt16) -> UInt8? {
        if a == 0x2D || a == 0x2B { // sign, then one digit
            guard let digit = javaDigit(b) else { return nil }
            if a == 0x2D { return digit == 0 ? 0 : nil }
            return UInt8(digit)
        }
        guard let high = javaDigit(a), let low = javaDigit(b) else { return nil }
        return UInt8(high * 16 + low)
    }

    /// `Character.digit(ch, 16)` for one UTF-16 code unit.
    private static func javaDigit(_ unit: UInt16) -> Int? {
        switch unit {
        case 0x30...0x39: return Int(unit - 0x30)
        case 0x41...0x46: return Int(unit - 0x41 + 10)
        case 0x61...0x66: return Int(unit - 0x61 + 10)
        case 0xFF21...0xFF26: return Int(unit - 0xFF21 + 10)
        case 0xFF41...0xFF46: return Int(unit - 0xFF41 + 10)
        default: break
        }
        guard let scalar = Unicode.Scalar(UInt32(unit)),
              scalar.properties.generalCategory == .decimalNumber,
              let value = scalar.properties.numericValue,
              value >= 0, value <= 9, value == value.rounded()
        else { return nil }
        return Int(value)
    }
}
