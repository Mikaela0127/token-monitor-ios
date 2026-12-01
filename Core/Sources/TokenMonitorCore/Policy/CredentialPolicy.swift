/// Where the hub credential may go. The manual shared secret also allows writes on the
/// hub, so the app keeps itself strictly read-only and narrow on the wire:
///
/// - only `GET` requests to the read endpoints carry it (never a write, never another
///   path, even through a future bug);
/// - only over https, or plain http to a host on the local network (a LAN Node hub
///   usually has no TLS), so it never crosses the internet in clear text.
///
/// The HTTP client must check the URL exactly as it sends it (scheme, host and decoded
/// path segments from the same parsed URL), so the check and the request cannot read the
/// same string differently.
///
/// Port of the Android `CredentialPolicy`. Every input the Android version refuses is
/// refused here too; a few ambiguous inputs it accepts are refused here as well (see the
/// notes on `isLocalHost`). All comparisons are on exact Unicode scalars or bytes, never
/// on Swift's canonical-equivalence `String ==`.
public enum CredentialPolicy {
    /// Read endpoints as trailing path segments (the base URL may carry a path prefix).
    private static let readEndpoints: [[String]] = [
        ["api", "stats"],
        ["api", "stats", "stream"],
        ["api", "history"],
        ["api", "link"],
    ]

    /// Host-name suffixes that only resolve on a local or private (WireGuard) network.
    private static let localSuffixes: [[UInt8]] =
        [".local", ".lan", ".home", ".home.arpa", ".internal", ".localdomain", ".ts.net"].map { Array($0.utf8) }

    /// Characters refused inside a decoded path segment: separators and query/fragment
    /// marks a decoding proxy would turn into a different path.
    private static let forbiddenSegmentScalars: Set<UInt32> = Set("/\\;%?#".unicodeScalars.map(\.value))

    /// [pathSegments] are decoded; a trailing empty segment (from a trailing slash) is
    /// ignored.
    public static func mayCarryCredential(method: String, scheme: String, host: String, pathSegments: [String]) -> Bool {
        guard method.utf8.elementsEqual("GET".utf8) else { return false }
        var segments = pathSegments
        if let last = segments.last, last.unicodeScalars.isEmpty { segments.removeLast() }
        // Anything that could be read as another path by a proxy or the hub is refused:
        // empty and dot segments, encoded separators or query/fragment marks, and anything
        // outside printable ASCII without space (0x21-0x7E). The last rule is stricter than
        // Android: it also refuses look-alikes such as fullwidth "？" or "／" that a
        // normalizing proxy could turn into a separator, and control characters.
        for segment in segments {
            let scalars = segment.unicodeScalars
            if scalars.isEmpty || segment.utf8.elementsEqual(".".utf8) || segment.utf8.elementsEqual("..".utf8) {
                return false
            }
            if scalars.contains(where: { !(0x21...0x7e).contains($0.value) || forbiddenSegmentScalars.contains($0.value) }) {
                return false
            }
        }
        let matchesEndpoint = readEndpoints.contains { endpoint in
            segments.count >= endpoint.count
                && zip(segments.suffix(endpoint.count), endpoint).allSatisfy { $0.utf8.elementsEqual($1.utf8) }
        }
        guard matchesEndpoint else { return false }
        return transportAllowed(scheme: scheme, host: host)
    }

    /// True for https (any non-empty host), or http to a local-network host.
    public static func transportAllowed(scheme: String, host: String) -> Bool {
        let lowered = IPLiteral.asciiLowercased(scheme.utf8)
        if lowered.elementsEqual("https".utf8) { return !host.unicodeScalars.isEmpty }
        if lowered.elementsEqual("http".utf8) { return isLocalHost(host) }
        return false
    }

    /// True when a host name or IP literal can only lead to the local network.
    ///
    /// Stricter than Android in these cases (Android accepts them, this refuses):
    /// - any non-ASCII character (Android lowercases Unicode and accepts Unicode letters
    ///   and digits, including non-ASCII digits in an IPv4 literal);
    /// - name characters other than ASCII letters, digits, `-` and `_`, and empty labels;
    /// - unbalanced brackets, or brackets around anything but an IPv6 literal;
    /// - a trailing dot after an IPv4 or IPv6 literal or after a single-label name (a
    ///   trailing dot is still accepted after a multi-label name, as on Android);
    /// - IPv6 text that is not a complete, valid address (Android checks the first group
    ///   only);
    /// - a zone id that is empty, has characters other than ASCII letters, digits, `.`,
    ///   `_` and `-`, has a leading, trailing or doubled `.`, or is on an address other
    ///   than link-local fe80::/10.
    public static func isLocalHost(_ rawHost: String) -> Bool {
        guard rawHost.unicodeScalars.allSatisfy(\.isASCII) else { return false }
        var host = IPLiteral.asciiLowercased(rawHost.utf8)
        let openBracket = UInt8(ascii: "["), closeBracket = UInt8(ascii: "]")
        if host.first == openBracket || host.last == closeBracket {
            guard host.count >= 2, host.first == openBracket, host.last == closeBracket else { return false }
            let inner = host[1..<(host.count - 1)]
            guard inner.contains(IPLiteral.colon) else { return false }
            return isLocalIPv6Literal(inner)
        }
        if host.contains(IPLiteral.colon) { return isLocalIPv6Literal(host[...]) }

        // One trailing dot is a fully qualified name; more is malformed.
        var hadTrailingDot = false
        if host.last == IPLiteral.dot {
            host.removeLast()
            hadTrailingDot = true
        }
        if host.isEmpty || host.last == IPLiteral.dot { return false }
        if let v4 = IPLiteral.ipv4(host[...]) {
            return !hadTrailingDot && isLocalIPv4(v4[0], v4[1])
        }
        // A name made only of digits and dots that is not a valid dotted quad (octal,
        // shorthand, decimal forms) is refused rather than guessed at.
        if host.allSatisfy({ IPLiteral.isDigit($0) || $0 == IPLiteral.dot }) { return false }
        let labels = host.split(separator: IPLiteral.dot, omittingEmptySubsequences: false)
        // The resolver also reads hex numbers ("0x08080808" is 8.8.8.8), whole or per part.
        if labels.contains(where: { $0.starts(with: "0x".utf8) }) { return false }
        let isNameByte: (UInt8) -> Bool = {
            IPLiteral.isAlpha($0) || IPLiteral.isDigit($0) || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_")
        }
        guard labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy(isNameByte) }) else { return false }
        // A single label with a trailing dot ("nas.", "ai.", "localhost.") is a fully
        // qualified top-level name: it skips the search domains and goes to public DNS,
        // where some top-level domains answer. Stricter than Android, which accepts it.
        if hadTrailingDot && labels.count == 1 { return false }

        let name = host[...]
        if name.elementsEqual("localhost".utf8) || IPLiteral.hasSuffix(name, Array(".localhost".utf8)) { return true }
        // A single-label name (http://nas:17321) only resolves through the local network.
        if labels.count == 1 {
            return name.allSatisfy { IPLiteral.isAlpha($0) || IPLiteral.isDigit($0) || $0 == UInt8(ascii: "-") }
        }
        return localSuffixes.contains { suffix in IPLiteral.hasSuffix(name, suffix) && name.count > suffix.count }
    }

    /// The same ranges for the address a plain-http connection actually reached
    /// ([address] is 4 or 16 raw bytes). Host-name rules alone trust DNS; this closes
    /// rebinding, search-domain expansion and public names under a "local" suffix.
    /// IPv4-mapped IPv6 addresses (16 bytes) are not local, as on Android.
    public static func isLocalAddress(_ address: [UInt8]) -> Bool {
        switch address.count {
        case 4:
            return isLocalIPv4(address[0], address[1])
        case 16:
            let loopback = address[0..<15].allSatisfy { $0 == 0 } && address[15] == 1
            return loopback || (address[0] & 0xfe) == 0xfc || (address[0] == 0xfe && (address[1] & 0xc0) == 0x80)
        default:
            return false
        }
    }

    /// Strictly parses an IP address literal (no brackets, no zone id, no surrounding
    /// whitespace) into 4 or 16 bytes for `isLocalAddress`. IPv4 must be a dotted quad
    /// without leading zeros; IPv6 must be complete RFC 4291 text. Returns nil otherwise.
    public static func parseIPAddress(_ literal: String) -> [UInt8]? {
        guard literal.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        let bytes = Array(literal.utf8)[...]
        return bytes.contains(IPLiteral.colon) ? IPLiteral.ipv6(bytes) : IPLiteral.ipv4(bytes)
    }

    private static func isLocalIPv4(_ a: UInt8, _ b: UInt8) -> Bool {
        a == 10 || a == 127
            || (a == 172 && (16...31).contains(b))
            || (a == 192 && b == 168)
            || (a == 169 && b == 254)
            // 100.64.0.0/10: carrier-grade NAT, also Tailscale's address range.
            || (a == 100 && (64...127).contains(b))
    }

    /// Loopback (`::1` exactly), link-local (fe80::/10) and unique-local (fc00::/7)
    /// literals only. [literal] is lowercased ASCII without brackets.
    private static func isLocalIPv6Literal(_ literal: ArraySlice<UInt8>) -> Bool {
        var address = literal
        var zone: ArraySlice<UInt8>?
        if let percent = literal.firstIndex(of: UInt8(ascii: "%")) {
            address = literal[literal.startIndex..<percent]
            zone = literal[(percent + 1)..<literal.endIndex]
        }
        if let zone {
            // A zone id only selects the interface for a link-local address, e.g. fe80::1%en0.
            let isZoneByte: (UInt8) -> Bool = {
                IPLiteral.isAlpha($0) || IPLiteral.isDigit($0) || $0 == UInt8(ascii: ".")
                    || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-")
            }
            guard !zone.isEmpty, zone.allSatisfy(isZoneByte) else { return false }
            // No empty dot-separated parts: Android refuses "fe80::1%en0..", and a trailing
            // dot after an IPv6 literal is refused here in any case.
            guard !zone.split(separator: IPLiteral.dot, omittingEmptySubsequences: false).contains(where: \.isEmpty)
            else { return false }
            guard address.first != IPLiteral.colon, let bytes = IPLiteral.ipv6(address) else { return false }
            return bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80
        }
        if address.elementsEqual("::1".utf8) { return true }
        // "::…" (including ::ffff:a.b.c.d) is not local: the first group must be written out.
        guard address.first != IPLiteral.colon, let bytes = IPLiteral.ipv6(address) else { return false }
        return (bytes[0] & 0xfe) == 0xfc || (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80)
    }
}
