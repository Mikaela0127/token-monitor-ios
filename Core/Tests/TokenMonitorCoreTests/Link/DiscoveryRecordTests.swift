import Testing
@testable import TokenMonitorCore

private let hubId = "fedcba9876543210"

private func scalars(_ text: String?) -> [Unicode.Scalar]? {
    text.map { Array($0.unicodeScalars) }
}

// MARK: - Ported from DiscoveryRecordTest.kt

@Suite struct DiscoveryRecordTests {
    @Test func readsTheContractTxtRecords() throws {
        let hub = try #require(
            discoveryFromService(
                serviceName: "tm-\(hubId)",
                host: "192.168.1.5",
                port: 17321,
                attributes: [
                    "id": hubId,
                    "name": "Studio%20Mac",
                    "v": "1",
                    "addrs": "192.168.1.5:17321,10.0.0.8:17321",
                ],
                lastSeenAt: 42
            )
        )
        #expect(hub.hubId == hubId)
        #expect(hub.hubName == "Studio Mac")
        #expect(hub.host == "192.168.1.5")
        #expect(hub.port == 17321)
        #expect(hub.addresses == ["192.168.1.5:17321", "10.0.0.8:17321"])
        #expect(hub.lastSeenAt == 42)
    }

    @Test func fallsBackToTheInstanceNameAndFirstAddress() throws {
        let hub = try #require(
            discoveryFromService(
                serviceName: "tm-\(hubId)",
                host: "",
                port: 17321,
                attributes: ["addrs": "192.168.1.5:17321"],
                lastSeenAt: 0
            )
        )
        #expect(hub.hubId == hubId)
        #expect(hub.host == "192.168.1.5")
        #expect(hub.hubName == "192.168.1.5")
    }

    @Test func decodesTheEncodedTxtNameAndKeepsPlusLiteral() throws {
        let encoded = try #require(
            discoveryFromService(
                serviceName: "tm-\(hubId)",
                host: "192.168.1.5",
                port: 17321,
                attributes: ["id": hubId, "name": "Studio%2BMac%20%25%20Done"],
                lastSeenAt: 0
            )
        )
        #expect(encoded.hubName == "Studio+Mac % Done")
        let literalPlus = try #require(
            discoveryFromService(
                serviceName: "tm-\(hubId)",
                host: "192.168.1.5",
                port: 17321,
                attributes: ["id": hubId, "name": "Studio+Mac"],
                lastSeenAt: 0
            )
        )
        #expect(literalPlus.hubName == "Studio+Mac")
    }

    @Test func dropsRecordsWithoutAnIdentityOrAddress() {
        #expect(
            discoveryFromService(
                serviceName: "tm-nothex", host: "192.168.1.5", port: 17321, attributes: [:], lastSeenAt: 0
            ) == nil
        )
        #expect(
            discoveryFromService(
                serviceName: "printer", host: "", port: 17321, attributes: ["id": hubId], lastSeenAt: 0
            ) == nil
        )
        #expect(
            discoveryFromService(
                serviceName: "tm-\(hubId)", host: "192.168.1.5", port: 0, attributes: ["id": hubId], lastSeenAt: 0
            ) == nil
        )
    }

    @Test func normalizesHubIdsAndNames() throws {
        #expect(normalizeHubId(" FEDCBA9876543210 ") == hubId)
        #expect(normalizeHubId("fedcba987654321") == nil)
        #expect(normalizeHubId("zzzzzzzzzzzzzzzz") == nil)
        #expect(displayName("One%0Aline") == "One line")
        #expect(displayName("   ") == nil)
        // Bidi overrides and zero-width marks are dropped; tabs become one space.
        #expect(cleanDisplayName("Hub\u{202E}\u{200B}\tevil") == "Hub evil")
        #expect(cleanDisplayName("\u{202E}\u{2066}") == nil)
        // No-break and Braille spaces collapse; tag characters (outside the BMP) are dropped.
        #expect(cleanDisplayName("a\u{A0}\u{A0}\u{2800}b") == "a b")
        #expect(cleanDisplayName("a\u{E0041}b") == "ab")
        // At most two combining marks per character; normal accents survive.
        #expect(scalars(cleanDisplayName("e\u{301}\u{301}\u{301}\u{301}")) == scalars("e\u{301}\u{301}"))
        #expect(scalars(cleanDisplayName("Caf\u{E9} Mac")) == scalars("Caf\u{E9} Mac"))
        let long = try #require(cleanDisplayName(String(repeating: "x", count: 100)))
        #expect(long.utf16.count == 60)
        #expect(hubIdFromInstanceName("tm-\(hubId)") == hubId)
        #expect(hubIdFromInstanceName("other-\(hubId)") == nil)
    }
}

// MARK: - Edge cases beyond the Android tests

@Suite struct DiscoveryRecordEdgeTests {
    @Test func txtIdWinsAndInstanceNameIsAFallback() throws {
        let other = "0000000000000001"
        let hub = try #require(
            discoveryFromService(serviceName: "tm-\(other)", host: "hub.local", port: 1, attributes: ["id": hubId], lastSeenAt: 0)
        )
        #expect(hub.hubId == hubId)
        #expect(hub.hubName == "hub.local")
        let fallback = try #require(
            discoveryFromService(serviceName: "tm-\(other)", host: "hub.local.", port: 1, attributes: ["id": "bogus"], lastSeenAt: 0)
        )
        #expect(fallback.hubId == other)
        #expect(fallback.host == "hub.local")
        #expect(hubIdFromInstanceName(hubId) == hubId)
        #expect(hubIdFromInstanceName("TM-\(hubId)") == nil)
    }

    @Test func badHostFallsBackToTheFirstTxtAddress() throws {
        let hub = try #require(
            discoveryFromService(
                serviceName: "tm-\(hubId)", host: "127.1", port: 17321,
                attributes: ["addrs": "bogus,010.0.0.1:1,10.0.0.9"], lastSeenAt: 0
            )
        )
        #expect(hub.host == "10.0.0.9")
        #expect(hub.addresses == ["10.0.0.9:17321"])
        #expect(
            discoveryFromService(serviceName: "tm-\(hubId)", host: "a b", port: 1, attributes: [:], lastSeenAt: 0) == nil
        )
        #expect(
            discoveryFromService(serviceName: "tm-\(hubId)", host: "hub.local", port: 65536, attributes: [:], lastSeenAt: 0) == nil
        )
    }

    @Test func percentDecodingFollowsUrlDecoder() {
        // No '%': returned as is, '+' included.
        #expect(percentDecode("a+b c") == "a+b c")
        // A bad escape makes URLDecoder throw; Android then keeps the raw text.
        #expect(percentDecode("50%") == "50%")
        #expect(percentDecode("%4") == "%4")
        #expect(percentDecode("%zz%20") == "%zz%20")
        #expect(percentDecode("%2B+%20") == "++ ")
        // Integer.parseInt quirks: a '-' sign is read, so "%-0" is a NUL byte.
        #expect(percentDecode("a%-0b") == "a\u{0}b")
        #expect(percentDecode("a%-1b") == "a%-1b")
        // '+' is replaced by "%2B" first, so the '+' sign form cannot decode.
        #expect(percentDecode("a%+1b") == "a%+1b")
        // Character.digit accepts Unicode decimal digits and full-width A-F.
        #expect(percentDecode("%\u{0664}\u{FF21}") == "J")
        // Consecutive escapes form one UTF-8 sequence; malformed bytes become U+FFFD.
        #expect(percentDecode("%E2%82%AC") == "\u{20AC}")
        #expect(percentDecode("%E2%82x") == "\u{FFFD}x")
        // Non-ASCII text passes through.
        #expect(percentDecode("caf\u{E9}%20") == "caf\u{E9} ")
    }

    @Test func cleanDisplayNameCategories() throws {
        // C1 controls and line/paragraph separators become spaces; soft hyphen (Cf) is dropped.
        #expect(cleanDisplayName("a\u{85}b\u{2028}c\u{2029}d\u{AD}e") == "a b c de")
        // Leading marks and marks after a space are dropped; enclosing marks count too.
        #expect(scalars(cleanDisplayName("\u{301}a \u{301}b\u{20DD}\u{20DD}\u{20DD}")) == scalars("a b\u{20DD}\u{20DD}"))
        // Trailing spaces are trimmed; emoji are one character each.
        #expect(cleanDisplayName("hi \u{3000}") == "hi")
        let emoji = String(repeating: "\u{1F600}", count: 70)
        let cut = try #require(cleanDisplayName(emoji))
        #expect(cut.unicodeScalars.count == 60)
        // The limit counts characters, not marks; marks after the 60th character are cut.
        let marked = String(repeating: "x", count: 60) + "\u{301}"
        #expect(cleanDisplayName(marked) == String(repeating: "x", count: 60))
        #expect(cleanDisplayName("") == nil)
    }
}
