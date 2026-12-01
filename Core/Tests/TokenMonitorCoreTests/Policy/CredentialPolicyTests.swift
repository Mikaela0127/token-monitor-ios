import Foundation
import Testing
@testable import TokenMonitorCore

/// Mirrors the Android test helper: scheme, bracket-free host and decoded path segments
/// from a parsed URL. Like OkHttp's `pathSegments`, the raw path is split on '/' first
/// and each segment is decoded afterwards, so "%2F" stays inside its segment.
private func mayCarry(_ method: String, _ url: String) -> Bool {
    guard let components = URLComponents(string: url) else {
        Issue.record("unparseable test URL \(url)")
        return false
    }
    var host = components.host ?? ""
    if host.hasPrefix("[") { host.removeFirst() }
    if host.hasSuffix("]") { host.removeLast() }
    var segments: [String] = []
    for raw in components.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).dropFirst() {
        guard let decoded = String(raw).removingPercentEncoding else {
            Issue.record("malformed escape in test URL \(url)")
            return false
        }
        segments.append(decoded)
    }
    return CredentialPolicy.mayCarryCredential(method: method, scheme: components.scheme ?? "", host: host, pathSegments: segments)
}

private func mayCarry(_ method: String, _ scheme: String, _ host: String, _ segments: [String]) -> Bool {
    CredentialPolicy.mayCarryCredential(method: method, scheme: scheme, host: host, pathSegments: segments)
}

/// Raw address bytes from the system parser, like `InetAddress.getByName(host).address`.
private func systemAddress(_ literal: String) -> [UInt8] {
    var v4 = in_addr()
    if inet_pton(AF_INET, literal, &v4) == 1 { return withUnsafeBytes(of: &v4) { Array($0) } }
    var v6 = in6_addr()
    if inet_pton(AF_INET6, literal, &v6) == 1 { return withUnsafeBytes(of: &v6) { Array($0) } }
    Issue.record("inet_pton rejected \(literal)")
    return []
}

private func local(_ literal: String) -> Bool {
    CredentialPolicy.isLocalAddress(systemAddress(literal))
}

// MARK: - Ported from CredentialPolicyTest.kt

@Suite struct CredentialPolicyTests {
    @Test func readEndpointsOverHttpsCarryTheCredential() {
        #expect(mayCarry("GET", "https://hub.example.com/api/stats"))
        #expect(mayCarry("GET", "https://hub.example.com/api/stats/stream"))
        #expect(mayCarry("GET", "https://hub.example.com/api/history"))
        #expect(mayCarry("GET", "https://example.com/tm/api/stats"))
    }

    @Test func writesAndOtherPathsNeverCarryIt() {
        #expect(!mayCarry("POST", "https://hub.example.com/api/stats"))
        #expect(!mayCarry("POST", "https://hub.example.com/api/ingest"))
        #expect(!mayCarry("PUT", "https://hub.example.com/api/subscriptions"))
        #expect(!mayCarry("DELETE", "https://hub.example.com/api/devices/x"))
        #expect(!mayCarry("GET", "https://hub.example.com/api/devices"))
        #expect(!mayCarry("GET", "https://hub.example.com/api/subscriptions"))
        #expect(!mayCarry("GET", "https://hub.example.com/"))
        // Decoded '?' or '#' inside a segment: a decoding proxy could truncate the path.
        #expect(!mayCarry("GET", "https", "hub.example.com", ["api", "devices?x=", "api", "stats"]))
        #expect(!mayCarry("GET", "https", "hub.example.com", ["api", "devices#", "api", "stats"]))
    }

    @Test func plainHttpOnlyToLocalHosts() {
        #expect(!mayCarry("GET", "http://hub.example.com/api/stats"))
        #expect(!mayCarry("GET", "http://203.0.113.7:17321/api/stats"))
        #expect(mayCarry("GET", "http://192.168.1.5:17321/api/stats"))
        #expect(mayCarry("GET", "http://10.0.0.2:17321/api/stats"))
        #expect(mayCarry("GET", "http://172.20.1.1:17321/api/stats"))
        #expect(mayCarry("GET", "http://100.101.102.103:17321/api/stats"))
        #expect(mayCarry("GET", "http://studio-mac.local:17321/api/stats"))
        #expect(mayCarry("GET", "http://[fd00::1]:17321/api/stats"))
        #expect(!mayCarry("GET", "ftp://192.168.1.5/api/stats"))
    }

    @Test func localHostDetection() {
        #expect(CredentialPolicy.isLocalHost("localhost"))
        #expect(CredentialPolicy.isLocalHost("127.0.0.1"))
        #expect(CredentialPolicy.isLocalHost("[::1]"))
        #expect(CredentialPolicy.isLocalHost("fe80::1"))
        #expect(CredentialPolicy.isLocalHost("box.home.arpa"))
        #expect(CredentialPolicy.isLocalHost("mac.tail1234.ts.net"))
        #expect(!CredentialPolicy.isLocalHost("172.32.0.1"))
        #expect(!CredentialPolicy.isLocalHost("100.128.0.1"))
        #expect(!CredentialPolicy.isLocalHost("192.168.1"))
        #expect(!CredentialPolicy.isLocalHost("local.example.com"))
        #expect(!CredentialPolicy.isLocalHost("2001:db8::1"))
        #expect(!CredentialPolicy.isLocalHost(""))
        // Numeric forms the resolver would turn into a public address.
        #expect(!CredentialPolicy.isLocalHost("0x08080808"))
        #expect(!CredentialPolicy.isLocalHost("0x7f000001"))
        #expect(!CredentialPolicy.isLocalHost("0x08.8.8.8"))
        #expect(!CredentialPolicy.isLocalHost("134744072"))
        #expect(!CredentialPolicy.isLocalHost("-400::1"))
        #expect(CredentialPolicy.isLocalHost("nas"))
    }

    @Test func connectedAddressCheck() {
        #expect(local("192.168.1.5"))
        #expect(local("10.1.2.3"))
        #expect(local("100.100.1.1"))
        #expect(local("127.0.0.1"))
        #expect(local("::1"))
        #expect(local("fd7a:115c:a1e0::1"))
        #expect(local("fe80::1"))
        #expect(!local("8.8.8.8"))
        #expect(!local("172.32.0.1"))
        #expect(!local("100.128.0.1"))
        #expect(!local("2001:db8::1"))
        #expect(!local("::"))
        #expect(!CredentialPolicy.isLocalAddress([]))
    }
}

// MARK: - Edge cases beyond the Android tests

@Suite struct CredentialPolicyEdgeTests {
    @Test func allReadEndpointsAndTrailingSlash() {
        #expect(mayCarry("GET", "https://hub.example.com/api/link"))
        #expect(mayCarry("GET", "https://hub.example.com/api/stats/"))
        #expect(mayCarry("GET", "https", "hub.example.com", ["api", "stats", ""]))
        // Only one trailing empty segment is ignored.
        #expect(!mayCarry("GET", "https", "hub.example.com", ["api", "stats", "", ""]))
        #expect(!mayCarry("GET", "https", "hub.example.com", ["api", "stats", "x"]))
        #expect(!mayCarry("GET", "https", "hub.example.com", ["stats"]))
        #expect(!mayCarry("GET", "https", "hub.example.com", []))
        #expect(!mayCarry("GET", "https", "hub.example.com", [""]))
    }

    @Test func methodIsExactAndCaseSensitive() {
        #expect(!mayCarry("get", "https", "hub.example.com", ["api", "stats"]))
        #expect(!mayCarry("GET ", "https", "hub.example.com", ["api", "stats"]))
        #expect(!mayCarry("HEAD", "https", "hub.example.com", ["api", "stats"]))
        #expect(!mayCarry("", "https", "hub.example.com", ["api", "stats"]))
    }

    @Test func endpointSegmentsCompareExactly() {
        #expect(!mayCarry("GET", "https", "hub.example.com", ["API", "stats"]))
        #expect(!mayCarry("GET", "https", "hub.example.com", ["api", "Stats"]))
        #expect(!mayCarry("GET", "https", "hub.example.com", ["api", "stats "]))
        // Fullwidth letters are not the ASCII endpoint.
        #expect(!mayCarry("GET", "https", "hub.example.com", ["api", "\u{FF53}tats"]))
    }

    @Test func pathTricksAreRefused() {
        let host = "hub.example.com"
        #expect(!mayCarry("GET", "https", host, ["api", "devices", "..", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, [".", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x", "", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["a/b", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["a\\b", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x;y", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x%2F", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x\u{0}", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x\n", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x\u{7F}", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x\u{85}", "api", "stats"]))
        // A combining mark after a separator still contains the separator scalar.
        #expect(!mayCarry("GET", "https", host, ["x;\u{301}", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x?\u{301}", "api", "stats"]))
        // Dots that are not a dot segment, and printable ASCII prefixes, are fine.
        #expect(mayCarry("GET", "https", host, ["...", "api", "stats"]))
        #expect(mayCarry("GET", "https", host, ["hub-1_x~", "api", "stats"]))
        // Stricter than Android: only printable ASCII without space (0x21-0x7E).
        #expect(!mayCarry("GET", "https", host, ["t\u{e9}st", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["a b", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["admin\u{FF1F}", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["admin\u{FF0F}x", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["\u{FF0E}\u{FF0E}", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["\u{2025}", "api", "stats"]))
        #expect(!mayCarry("GET", "https", host, ["x\u{200B}", "api", "stats"]))
    }

    @Test func transportRules() {
        #expect(CredentialPolicy.transportAllowed(scheme: "HTTPS", host: "hub.example.com"))
        #expect(!CredentialPolicy.transportAllowed(scheme: "https", host: ""))
        #expect(CredentialPolicy.transportAllowed(scheme: "Http", host: "192.168.1.5"))
        #expect(!CredentialPolicy.transportAllowed(scheme: "http", host: "hub.example.com"))
        #expect(!CredentialPolicy.transportAllowed(scheme: "ws", host: "192.168.1.5"))
        #expect(!CredentialPolicy.transportAllowed(scheme: "wss", host: "hub.example.com"))
        #expect(!CredentialPolicy.transportAllowed(scheme: "https ", host: "hub.example.com"))
        #expect(!CredentialPolicy.transportAllowed(scheme: "", host: "hub.example.com"))
    }

    @Test func ipv4LiteralsMustBeStrictDottedQuads() {
        #expect(CredentialPolicy.isLocalHost("192.168.1.1"))
        #expect(CredentialPolicy.isLocalHost("169.254.1.1"))
        #expect(CredentialPolicy.isLocalHost("172.16.0.1"))
        #expect(CredentialPolicy.isLocalHost("172.31.255.255"))
        #expect(CredentialPolicy.isLocalHost("100.64.0.1"))
        #expect(CredentialPolicy.isLocalHost("100.127.255.255"))
        #expect(!CredentialPolicy.isLocalHost("172.15.0.1"))
        #expect(!CredentialPolicy.isLocalHost("100.63.0.1"))
        #expect(!CredentialPolicy.isLocalHost("0.0.0.0"))
        #expect(!CredentialPolicy.isLocalHost("8.8.8.8"))
        // Octal, shorthand, overlong and out-of-range forms.
        #expect(!CredentialPolicy.isLocalHost("0177.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("010.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("192.168.001.1"))
        #expect(!CredentialPolicy.isLocalHost("127.1"))
        #expect(!CredentialPolicy.isLocalHost("127.0.1"))
        #expect(!CredentialPolicy.isLocalHost("10.0.0.1.5"))
        #expect(!CredentialPolicy.isLocalHost("256.168.1.1"))
        #expect(!CredentialPolicy.isLocalHost("192.168.1.1000"))
        #expect(!CredentialPolicy.isLocalHost("2130706433"))
        #expect(!CredentialPolicy.isLocalHost("0x7f.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("0X7F000001"))
        #expect(!CredentialPolicy.isLocalHost("127.0x0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("10.0.0.1 "))
        #expect(!CredentialPolicy.isLocalHost(" 10.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("10.0.0.1\u{0}"))
        // Non-ASCII digits (Android reads Arabic-Indic digits as 192.168.1.1; refused here).
        #expect(!CredentialPolicy.isLocalHost("\u{661}\u{669}\u{662}.\u{661}\u{666}\u{668}.\u{661}.\u{661}"))
        // Fullwidth digits and dots.
        #expect(!CredentialPolicy.isLocalHost("\u{FF11}\u{FF10}.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("10\u{FF0E}0.0.1"))
    }

    @Test func trailingDots() {
        // One trailing dot after a multi-label name is a fully qualified name (as on
        // Android).
        #expect(CredentialPolicy.isLocalHost("studio-mac.local."))
        #expect(CredentialPolicy.isLocalHost("app.localhost."))
        // Stricter than Android: a single label with a trailing dot is a top-level name
        // that skips the search domains, so it is refused, localhost included.
        #expect(!CredentialPolicy.isLocalHost("nas."))
        #expect(!CredentialPolicy.isLocalHost("ai."))
        #expect(!CredentialPolicy.isLocalHost("xn--p1ai."))
        #expect(!CredentialPolicy.isLocalHost("localhost."))
        #expect(!CredentialPolicy.isLocalHost("LOCALHOST."))
        // Without the dot, single labels stay local as before.
        #expect(CredentialPolicy.isLocalHost("nas"))
        #expect(CredentialPolicy.isLocalHost("localhost"))
        #expect(!CredentialPolicy.isLocalHost("studio-mac.local.."))
        #expect(!CredentialPolicy.isLocalHost("."))
        #expect(!CredentialPolicy.isLocalHost(".."))
        // Stricter than Android: no trailing dot after an IP literal.
        #expect(!CredentialPolicy.isLocalHost("127.0.0.1."))
        #expect(!CredentialPolicy.isLocalHost("192.168.1.5."))
        #expect(!CredentialPolicy.isLocalHost("fe80::1."))
        #expect(!CredentialPolicy.isLocalHost("[::1]."))
    }

    @Test func ipv6LiteralsMustBeValidAndLocal() {
        #expect(CredentialPolicy.isLocalHost("::1"))
        #expect(CredentialPolicy.isLocalHost("FD00::1"))
        #expect(CredentialPolicy.isLocalHost("[FE80::1]"))
        #expect(CredentialPolicy.isLocalHost("fc00::"))
        #expect(CredentialPolicy.isLocalHost("febf::1"))
        #expect(CredentialPolicy.isLocalHost("fe80:0:0:0:0:0:0:1"))
        #expect(CredentialPolicy.isLocalHost("fd7a:115c:a1e0::1"))
        #expect(CredentialPolicy.isLocalHost("fd00::192.168.1.1"))
        #expect(!CredentialPolicy.isLocalHost("fec0::1"))
        #expect(!CredentialPolicy.isLocalHost("fe00::1"))
        #expect(!CredentialPolicy.isLocalHost("fb00::1"))
        #expect(!CredentialPolicy.isLocalHost("::"))
        #expect(!CredentialPolicy.isLocalHost("::0"))
        // Expanded loopback is refused (Android accepts "::1" only, too).
        #expect(!CredentialPolicy.isLocalHost("0::1"))
        #expect(!CredentialPolicy.isLocalHost("0:0:0:0:0:0:0:1"))
        // IPv4-mapped and -compatible forms, local or not, are refused.
        #expect(!CredentialPolicy.isLocalHost("::ffff:127.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("::ffff:192.168.1.1"))
        #expect(!CredentialPolicy.isLocalHost("::ffff:8.8.8.8"))
        #expect(!CredentialPolicy.isLocalHost("::ffff:7f00:1"))
        #expect(!CredentialPolicy.isLocalHost("::127.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("0:0:0:0:0:ffff:7f00:1"))
        #expect(!CredentialPolicy.isLocalHost("64:ff9b::8.8.8.8"))
        // Malformed text (Android checks only the first group and accepts these).
        #expect(!CredentialPolicy.isLocalHost("fd00:zzzz::1"))
        #expect(!CredentialPolicy.isLocalHost("fd00::1::2"))
        #expect(!CredentialPolicy.isLocalHost("fd00:1:2:3:4:5:6:7:8"))
        #expect(!CredentialPolicy.isLocalHost("fd00:::1"))
        #expect(!CredentialPolicy.isLocalHost("fd00:1"))
        #expect(!CredentialPolicy.isLocalHost("fd00::12345"))
        #expect(!CredentialPolicy.isLocalHost("fd00::010.0.0.1"))
        #expect(!CredentialPolicy.isLocalHost("fd00::1.2.3"))
        #expect(!CredentialPolicy.isLocalHost("fd00::1.2.3.4:5"))
        #expect(!CredentialPolicy.isLocalHost("0fd00::1"))
        #expect(!CredentialPolicy.isLocalHost(":fd00::1"))
        #expect(!CredentialPolicy.isLocalHost("fd00::1 "))
        #expect(!CredentialPolicy.isLocalHost("192.168.1.5:17321"))
        #expect(!CredentialPolicy.isLocalHost("localhost:17321"))
        // Brackets must be balanced and hold an IPv6 literal.
        #expect(!CredentialPolicy.isLocalHost("[::1"))
        #expect(!CredentialPolicy.isLocalHost("::1]"))
        #expect(!CredentialPolicy.isLocalHost("[localhost]"))
        #expect(!CredentialPolicy.isLocalHost("[127.0.0.1]"))
        #expect(!CredentialPolicy.isLocalHost("[[::1]]"))
        #expect(!CredentialPolicy.isLocalHost("[]"))
        #expect(!CredentialPolicy.isLocalHost("["))
    }

    @Test func zoneIds() {
        #expect(CredentialPolicy.isLocalHost("fe80::1%en0"))
        #expect(CredentialPolicy.isLocalHost("fe80::1%wlan0"))
        #expect(CredentialPolicy.isLocalHost("[fe80::1%25en0]"))
        #expect(CredentialPolicy.isLocalHost("fe80::1%3"))
        // Stricter than Android: empty or odd zones, zones on non-link-local addresses.
        #expect(!CredentialPolicy.isLocalHost("fe80::1%"))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%en0/x"))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%en 0"))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%en0%en1"))
        #expect(!CredentialPolicy.isLocalHost("fd00::1%en0"))
        #expect(!CredentialPolicy.isLocalHost("::1%lo0"))
        #expect(!CredentialPolicy.isLocalHost("2001:db8::1%en0"))
        #expect(!CredentialPolicy.isLocalHost("fe80:zz::1%en0"))
        // Dots in a zone: Android refuses a doubled trailing dot; empty parts are refused.
        #expect(CredentialPolicy.isLocalHost("fe80::1%eth0.100"))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%en0.."))
        #expect(!CredentialPolicy.isLocalHost("[fe80::1%en0..]"))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%.."))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%en0."))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%.en0"))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%a..b"))
        #expect(!CredentialPolicy.isLocalHost("fe80::1%."))
        #expect(!mayCarry("GET", "http", "fe80::1%en0..", ["api", "stats"]))
    }

    @Test func encodedSeparatorsInAParsedUrlStayInTheirSegment() {
        #expect(!mayCarry("GET", "https://hub.example.com/x%2Fapi/stats"))
        #expect(!mayCarry("GET", "https://hub.example.com/api%2Fstats"))
        #expect(!mayCarry("GET", "https://hub.example.com/x%3F/api/stats"))
        #expect(!mayCarry("GET", "https://hub.example.com/%2E%2E/api/stats"))
        // A valid UTF-8 escape decodes to a non-ASCII segment, which is refused.
        #expect(!mayCarry("GET", "https://hub.example.com/t%C3%A9st/api/stats"))
        #expect(!mayCarry("GET", "https://hub.example.com/admin%EF%BC%9F/api/stats"))
        #expect(mayCarry("GET", "https://hub.example.com/base-1/api/stats"))
        #expect(!mayCarry("GET", "https://hub.example.com/a%20b/api/stats"))
        // A double-encoded escape decodes to a literal '%', which stays refused.
        #expect(!mayCarry("GET", "https://hub.example.com/%252e%252e/api/stats"))
        #expect(!mayCarry("GET", "https://hub.example.com/api%252fadmin/api/stats"))
    }

    @Test func trailingDotHostsInParsedUrls() {
        #expect(!mayCarry("GET", "http://nas./api/stats"))
        #expect(!mayCarry("GET", "http://localhost./api/stats"))
        #expect(!mayCarry("GET", "http://Nas./api/stats"))
        #expect(!mayCarry("GET", "http://nas../api/stats"))
        #expect(mayCarry("GET", "http://nas/api/stats"))
        #expect(mayCarry("GET", "http://studio-mac.local./api/stats"))
    }

    @Test func segmentScalarRangeBoundaries() {
        let host = "hub.example.com"
        for refused: UInt32 in [0x1F, 0x20, 0x7F, 0x80, 0x9F, 0xA0] {
            let s = "x" + String(Unicode.Scalar(refused)!)
            #expect(!mayCarry("GET", "https", host, [s, "api", "stats"]), "U+\(String(refused, radix: 16))")
        }
        #expect(mayCarry("GET", "https", host, ["!", "api", "stats"]))
        #expect(mayCarry("GET", "https", host, ["~", "api", "stats"]))
    }

    @Test func hostNames() {
        #expect(CredentialPolicy.isLocalHost("LOCALHOST"))
        #expect(CredentialPolicy.isLocalHost("app.localhost"))
        #expect(CredentialPolicy.isLocalHost("Studio-Mac.LOCAL"))
        #expect(CredentialPolicy.isLocalHost("nas.lan"))
        #expect(CredentialPolicy.isLocalHost("nas.home"))
        #expect(CredentialPolicy.isLocalHost("hub.internal"))
        #expect(CredentialPolicy.isLocalHost("hub.localdomain"))
        #expect(CredentialPolicy.isLocalHost("my_box.lan"))
        #expect(CredentialPolicy.isLocalHost("nas-2"))
        // Any single-label name is local, whatever it looks like (as on Android).
        #expect(CredentialPolicy.isLocalHost("local"))
        #expect(CredentialPolicy.isLocalHost("ts"))
        #expect(CredentialPolicy.isLocalHost("evil-local"))
        #expect(CredentialPolicy.isLocalHost("notlocalhost"))
        #expect(!CredentialPolicy.isLocalHost(".local"))
        #expect(!CredentialPolicy.isLocalHost(".ts.net"))
        #expect(!CredentialPolicy.isLocalHost("ts.net"))
        #expect(!CredentialPolicy.isLocalHost("example.local.com"))
        #expect(!CredentialPolicy.isLocalHost("localhost.example.com"))
        #expect(!CredentialPolicy.isLocalHost("example.comlocal"))
        #expect(!CredentialPolicy.isLocalHost("0x10.local"))
        #expect(!CredentialPolicy.isLocalHost("box.0xff.lan"))
        // Single-label names: ASCII letters, digits and '-' only.
        #expect(!CredentialPolicy.isLocalHost("nas_1"))
        #expect(!CredentialPolicy.isLocalHost("nas box"))
        // Stricter than Android: empty labels, non-ASCII and other characters.
        #expect(!CredentialPolicy.isLocalHost("a..local"))
        #expect(!CredentialPolicy.isLocalHost("..local"))
        #expect(!CredentialPolicy.isLocalHost(".x.local"))
        #expect(!CredentialPolicy.isLocalHost(".localhost"))
        #expect(!CredentialPolicy.isLocalHost("b\u{FC}ro.local"))
        #expect(!CredentialPolicy.isLocalHost("n\u{E0}s"))
        #expect(!CredentialPolicy.isLocalHost("evil.com/x.local"))
        #expect(!CredentialPolicy.isLocalHost("evil.com\u{0}.local"))
        #expect(!CredentialPolicy.isLocalHost("evil.com#.local"))
        #expect(!CredentialPolicy.isLocalHost("evil.com@nas.local"))
        #expect(!CredentialPolicy.isLocalHost("a b.local"))
        #expect(!CredentialPolicy.isLocalHost("evil%2ecom.local"))
        #expect(CredentialPolicy.isLocalHost("xn--bro-hoa.local"))
        // Kelvin sign lowercases to 'k' in Unicode; non-ASCII is refused before that.
        #expect(!CredentialPolicy.isLocalHost("loca\u{212A}host"))
    }

    @Test func connectedAddressRanges() {
        #expect(local("172.16.0.1"))
        #expect(local("172.31.255.255"))
        #expect(local("169.254.10.10"))
        #expect(local("100.64.0.0"))
        #expect(local("100.127.255.255"))
        #expect(!local("172.15.255.255"))
        #expect(!local("100.63.255.255"))
        #expect(!local("0.0.0.0"))
        #expect(!local("255.255.255.255"))
        #expect(local("fc00::"))
        #expect(local("fdff:ffff::1"))
        #expect(local("febf::1"))
        #expect(!local("fec0::1"))
        #expect(!local("fe00::1"))
        #expect(!local("fbff::1"))
        #expect(!local("::2"))
        #expect(!local("::ffff:0:1"))
        // IPv4-mapped addresses are 16 bytes here and not local, as on Android.
        #expect(!CredentialPolicy.isLocalAddress([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 192, 168, 1, 1]))
        #expect(!CredentialPolicy.isLocalAddress([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 127, 0, 0, 1]))
        #expect(!CredentialPolicy.isLocalAddress([192, 168, 1]))
        #expect(!CredentialPolicy.isLocalAddress([192, 168, 1, 1, 0]))
        #expect(!CredentialPolicy.isLocalAddress(Array(repeating: 0, count: 15) + [1, 0]))
        #expect(!CredentialPolicy.isLocalAddress(Array(repeating: 0, count: 15)))
        #expect(CredentialPolicy.isLocalAddress(Array(repeating: 0, count: 15) + [1]))
    }

    @Test func parseIPAddressMatchesTheSystemParserOnCanonicalForms() {
        let valid = [
            "0.0.0.0", "8.8.8.8", "192.168.1.5", "255.255.255.255", "10.0.0.1",
            "::", "::1", "fe80::1", "FE80::1", "fd7a:115c:a1e0::1", "2001:db8::1",
            "1:2:3:4:5:6:7:8", "1:2:3:4:5:6:7::", "::2:3:4:5:6:7:8", "1::8",
            "::ffff:192.168.1.1", "fd00::192.168.1.1", "1:2:3:4:5:6:1.2.3.4",
            "0000:0000:0000:0000:0000:0000:0000:0001",
        ]
        for literal in valid {
            #expect(CredentialPolicy.parseIPAddress(literal) == systemAddress(literal), "\(literal)")
        }
    }

    @Test func parseIPAddressRefusesAmbiguousForms() {
        let invalid = [
            "", " ", "1.2.3", "1.2.3.4.5", "01.2.3.4", "1.2.3.04", "256.0.0.1", "1.2.3.4 ",
            "0x7f.0.0.1", "0x7f000001", "2130706433", "127.1", "1..2.3", ".1.2.3.4", "1.2.3.4.",
            "[::1]", "::1%lo0", "fe80::1%en0", ":::", "1:::2", "1::2::3", ":1::2", "1::2:",
            "1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8::", "::1:2:3:4:5:6:7:8",
            "12345::1", "g::1", "::1.2.3", "::01.2.3.4", "1.2.3.4::", "::1.2.3.4:1",
            "1:2:3:4:5:6:7:1.2.3.4", "\u{661}.\u{662}.\u{663}.\u{664}", "::\u{FF11}",
        ]
        for literal in invalid {
            #expect(CredentialPolicy.parseIPAddress(literal) == nil, "\(literal)")
        }
    }
}
