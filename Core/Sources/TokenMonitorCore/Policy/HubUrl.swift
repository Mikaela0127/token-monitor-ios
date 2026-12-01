/// Normalizes a hub base URL typed or pasted by the user: `scheme://authority/path`
/// with the scheme lowercased, the authority kept as typed and trailing slashes removed.
/// Returns nil for anything that is not a plain http(s) origin with an optional path,
/// including URLs that carry credentials, a query or a fragment.
///
/// Port of the Android `normalizeHubUrl` (java.net.URI based). Every input Android
/// refuses is refused here; for every input both accept the result is the same. Stricter
/// than Android (Android accepts, this refuses):
/// - any character outside printable ASCII, and any `%` escape (Android decodes escapes
///   in the path and authority into the result, so `%3F` would become a real `?`);
/// - an `@` in the authority, even with empty user info (`https://@hub`);
/// - an empty port, port 0 or a port above 65535;
/// - IPv4-looking hosts that are not a strict dotted quad (leading zeros), all-digit
///   host names (`http://134744072`) and labels starting with `0x`;
/// - IPv6 literals with a zone id or with leading zeros in an embedded IPv4 part;
/// - `.` and `..` path segments;
/// - leading or trailing whitespace other than ASCII whitespace, U+001C–U+001F and the
///   Unicode space and line/paragraph separators is not trimmed (so the URL is refused).
public func normalizeHubUrl(_ raw: String) -> String? {
    HubUrl.normalize(raw)
}

enum HubUrl {
    private static let slash = UInt8(ascii: "/")
    private static let question = UInt8(ascii: "?")
    private static let hash = UInt8(ascii: "#")

    /// Path characters java.net.URI accepts (RFC 2396 unreserved and path reserved
    /// characters), without `%` escapes.
    private static let pathBytes: Set<UInt8> =
        Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.!~*'();:@&=+$,/".utf8)

    static func normalize(_ raw: String) -> String? {
        let scalars = Array(raw.unicodeScalars)
        var lo = 0, hi = scalars.count
        while lo < hi && isTrimmable(scalars[lo]) { lo += 1 }
        while hi > lo && isTrimmable(scalars[hi - 1]) { hi -= 1 }
        guard lo < hi else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hi - lo)
        for scalar in scalars[lo..<hi] {
            guard scalar.value > 0x20 && scalar.value < 0x7f, scalar != "%" else { return nil }
            bytes.append(UInt8(scalar.value))
        }

        // Scheme: everything before the first ':', which must come before any '/', '?', '#'.
        guard let colon = bytes.firstIndex(of: IPLiteral.colon),
              !bytes[..<colon].contains(where: { $0 == slash || $0 == question || $0 == hash })
        else { return nil }
        let scheme = IPLiteral.asciiLowercased(bytes[..<colon])
        guard scheme.elementsEqual("http".utf8) || scheme.elementsEqual("https".utf8) else { return nil }

        // Hierarchical with an authority: "//" right after the scheme.
        let afterScheme = bytes[(colon + 1)...]
        guard afterScheme.starts(with: [slash, slash]) else { return nil }
        let authorityStart = colon + 3
        let authorityEnd = bytes[authorityStart...].firstIndex(where: { $0 == slash || $0 == question || $0 == hash })
            ?? bytes.endIndex
        let authority = bytes[authorityStart..<authorityEnd]
        guard isValidAuthority(authority) else { return nil }

        // Any fragment, even an empty one, is refused; a query must be empty.
        let rest = bytes[authorityEnd...]
        if rest.contains(hash) { return nil }
        var path = rest
        if let q = rest.firstIndex(of: question) {
            guard q + 1 == rest.endIndex else { return nil }
            path = rest[rest.startIndex..<q]
        }
        guard path.allSatisfy(pathBytes.contains) else { return nil }
        let segments = path.split(separator: slash, omittingEmptySubsequences: false)
        if segments.contains(where: { $0.elementsEqual([IPLiteral.dot]) || $0.elementsEqual([IPLiteral.dot, IPLiteral.dot]) }) {
            return nil
        }
        while path.last == slash { path.removeLast() }

        return String(decoding: scheme, as: UTF8.self) + "://"
            + String(decoding: authority, as: UTF8.self) + String(decoding: path, as: UTF8.self)
    }

    /// `host[:port]`, where host is a bracketed IPv6 literal, a strict dotted quad, or a
    /// host name in java.net.URI's grammar. No user info.
    private static func isValidAuthority(_ authority: ArraySlice<UInt8>) -> Bool {
        guard !authority.isEmpty, !authority.contains(UInt8(ascii: "@")) else { return false }
        let hostEnd: Int
        if authority.first == UInt8(ascii: "[") {
            guard let close = authority.firstIndex(of: UInt8(ascii: "]")) else { return false }
            guard IPLiteral.ipv6(authority[(authority.startIndex + 1)..<close]) != nil else { return false }
            hostEnd = close + 1
        } else {
            hostEnd = authority.firstIndex(of: IPLiteral.colon) ?? authority.endIndex
            guard isValidHostName(authority[authority.startIndex..<hostEnd]) else { return false }
        }
        if hostEnd == authority.endIndex { return true }
        guard authority[hostEnd] == IPLiteral.colon else { return false }
        return isValidPort(authority[(hostEnd + 1)...])
    }

    private static func isValidPort(_ port: ArraySlice<UInt8>) -> Bool {
        guard (1...5).contains(port.count), port.allSatisfy(IPLiteral.isDigit) else { return false }
        let value = port.reduce(0) { $0 * 10 + Int($1 - 0x30) }
        return (1...65535).contains(value)
    }

    private static func isValidHostName(_ host: ArraySlice<UInt8>) -> Bool {
        guard !host.isEmpty else { return false }
        if host.allSatisfy({ IPLiteral.isDigit($0) || $0 == IPLiteral.dot }) {
            return IPLiteral.ipv4(host) != nil
        }
        var labels = host.split(separator: IPLiteral.dot, omittingEmptySubsequences: false)
        // One trailing dot (a fully qualified name) is allowed.
        if labels.count > 1, labels.last?.isEmpty == true { labels.removeLast() }
        let dash = UInt8(ascii: "-")
        for label in labels {
            guard let first = label.first, let last = label.last, first != dash, last != dash,
                  label.allSatisfy({ IPLiteral.isAlpha($0) || IPLiteral.isDigit($0) || $0 == dash })
            else { return false }
            // Hex numbers a resolver would read as an address ("0x7f000001").
            if IPLiteral.asciiLowercased(label.prefix(2)).elementsEqual("0x".utf8) { return false }
        }
        // As in java.net.URI: in a multi-label name the rightmost label starts with a letter.
        if labels.count > 1, let first = labels.last?.first, !IPLiteral.isAlpha(first) { return false }
        return true
    }

    /// Whitespace that Kotlin's `trim()` also removes.
    private static func isTrimmable(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09...0x0d, 0x1c...0x20: return true
        default: break
        }
        switch scalar.properties.generalCategory {
        case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
        default: return false
        }
    }
}
