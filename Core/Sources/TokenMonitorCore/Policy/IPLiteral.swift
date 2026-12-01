// Strict textual IP address parsing shared by CredentialPolicy and normalizeHubUrl.
//
// Only the canonical, unambiguous forms are accepted: dotted-quad IPv4 with exactly four
// decimal parts and no leading zeros, and RFC 4291 IPv6 text (hex groups of one to four
// digits, at most one "::", an optional dotted-quad tail). Everything a resolver might
// read differently (octal, hex, shorthand or single-number IPv4, zone ids, brackets,
// surrounding whitespace) is refused.

enum IPLiteral {
    static let colon = UInt8(ascii: ":")
    static let dot = UInt8(ascii: ".")

    static func isDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }

    static func isAlpha(_ c: UInt8) -> Bool { (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) }

    static func isHexDigit(_ c: UInt8) -> Bool {
        isDigit(c) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66)
    }

    static func hexValue(_ c: UInt8) -> UInt16 {
        if isDigit(c) { return UInt16(c - 0x30) }
        if c >= 0x61 { return UInt16(c - 0x61 + 10) }
        return UInt16(c - 0x41 + 10)
    }

    /// ASCII-only lowercasing: other bytes (including UTF-8 continuation bytes) are kept.
    static func asciiLowercased<S: Sequence>(_ bytes: S) -> [UInt8] where S.Element == UInt8 {
        bytes.map { ($0 >= 0x41 && $0 <= 0x5a) ? $0 + 0x20 : $0 }
    }

    static func hasSuffix(_ bytes: ArraySlice<UInt8>, _ suffix: [UInt8]) -> Bool {
        bytes.count >= suffix.count && bytes.suffix(suffix.count).elementsEqual(suffix)
    }

    /// Strict dotted-decimal IPv4: four parts of one to three ASCII digits, no leading
    /// zeros, each at most 255.
    static func ipv4(_ s: ArraySlice<UInt8>) -> [UInt8]? {
        let parts = s.split(separator: dot, omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(4)
        for part in parts {
            guard (1...3).contains(part.count), part.allSatisfy(isDigit) else { return nil }
            if part.count > 1 && part.first == UInt8(ascii: "0") { return nil }
            let value = part.reduce(0) { $0 * 10 + Int($1 - 0x30) }
            guard value <= 255 else { return nil }
            out.append(UInt8(value))
        }
        return out
    }

    /// Strict RFC 4291 IPv6 text form without brackets or zone id; returns 16 bytes.
    static func ipv6(_ s: ArraySlice<UInt8>) -> [UInt8]? {
        // Locate the single permitted "::".
        var compressedAt: Int?
        var i = s.startIndex
        while i + 1 < s.endIndex {
            if s[i] == colon && s[i + 1] == colon {
                if compressedAt != nil { return nil }
                compressedAt = i
                i += 2
            } else {
                i += 1
            }
        }
        var groups: [UInt16]
        if let at = compressedAt {
            guard let head = hexGroups(s[s.startIndex..<at], dottedTailAllowed: false),
                  let tail = hexGroups(s[(at + 2)..<s.endIndex], dottedTailAllowed: true),
                  head.count + tail.count <= 7
            else { return nil }
            groups = head + Array(repeating: 0, count: 8 - head.count - tail.count) + tail
        } else {
            guard let all = hexGroups(s, dottedTailAllowed: true), all.count == 8 else { return nil }
            groups = all
        }
        return groups.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xff)] }
    }

    /// Colon-separated hex groups; the last one may be a dotted quad (two groups).
    private static func hexGroups(_ s: ArraySlice<UInt8>, dottedTailAllowed: Bool) -> [UInt16]? {
        if s.isEmpty { return [] }
        let parts = s.split(separator: colon, omittingEmptySubsequences: false)
        var out: [UInt16] = []
        for (index, part) in parts.enumerated() {
            if index == parts.count - 1 && dottedTailAllowed && part.contains(dot) {
                guard let v4 = ipv4(part) else { return nil }
                out.append(UInt16(v4[0]) << 8 | UInt16(v4[1]))
                out.append(UInt16(v4[2]) << 8 | UInt16(v4[3]))
            } else {
                guard (1...4).contains(part.count), part.allSatisfy(isHexDigit) else { return nil }
                out.append(part.reduce(0) { $0 << 4 | hexValue($1) })
            }
        }
        return out
    }
}
