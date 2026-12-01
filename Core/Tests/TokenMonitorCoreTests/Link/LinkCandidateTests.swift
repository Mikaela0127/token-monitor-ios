import Testing
@testable import TokenMonitorCore

private let hubId = "0123456789abcdef"

private func discovered(_ host: String, port: Int = 17321, addresses: [String] = []) -> DiscoveredHub {
    DiscoveredHub(hubId: hubId, hubName: "Studio Mac", host: host, port: port, addresses: addresses, lastSeenAt: 1_000)
}

// MARK: - Ported from LinkCandidateTest.kt

@Suite struct LinkCandidateTests {
    @Test func ordersDiscoveredThenLastGoodThenStoredCandidates() {
        let urls = orderedBaseUrls(
            discovered: discovered("192.168.1.5"),
            lastGoodUrl: "http://192.168.1.4:17321",
            candidates: ["10.0.0.8:17321", "192.168.1.9:17321"]
        )
        #expect(
            urls == [
                "http://192.168.1.5:17321",
                "http://192.168.1.4:17321",
                "http://10.0.0.8:17321",
                "http://192.168.1.9:17321",
            ]
        )
    }

    @Test func deduplicatesRepeatedAddresses() {
        let urls = orderedBaseUrls(
            discovered: discovered("192.168.1.5", addresses: ["192.168.1.5:17321"]),
            lastGoodUrl: "http://192.168.1.5:17321/",
            candidates: ["192.168.1.5:17321"]
        )
        #expect(urls == ["http://192.168.1.5:17321"])
    }

    @Test func discoveredTxtAddressesFollowTheSrvResult() {
        let urls = orderedBaseUrls(
            discovered: discovered("tm-hub.local", addresses: ["192.168.1.5:17321"]),
            lastGoodUrl: nil,
            candidates: []
        )
        #expect(urls == ["http://tm-hub.local:17321", "http://192.168.1.5:17321"])
    }

    @Test func offlineWithNothingResolvedIsEmpty() {
        #expect(orderedBaseUrls(discovered: nil, lastGoodUrl: nil, candidates: []).isEmpty)
        #expect(orderedBaseUrls(discovered: nil, lastGoodUrl: "", candidates: ["garbage", "1.2.3.4:99999"]).isEmpty)
    }

    @Test func ignoresNonHttpLastGoodUrl() {
        #expect(orderedBaseUrls(discovered: nil, lastGoodUrl: "ftp://192.168.1.5:17321", candidates: []).isEmpty)
        #expect(orderedBaseUrls(discovered: nil, lastGoodUrl: "http://user:pass@192.168.1.5:17321", candidates: []).isEmpty)
    }

    @Test func validatesIpv4Candidates() {
        #expect(normalizeCandidate(" 192.168.1.5:17321 ") == "192.168.1.5:17321")
        #expect(normalizeCandidate("192.168.1.5", fallbackPort: 17321) == "192.168.1.5:17321")
        #expect(normalizeCandidate("256.1.1.1:1") == nil)
        #expect(normalizeCandidate("192.168.1:1") == nil)
        #expect(normalizeCandidate("192.168.1.5:0") == nil)
        #expect(normalizeCandidate("tm-hub.local:17321") == nil)
        #expect(normalizeCandidate("10.0.0.8") == nil)
        #expect(
            parseCandidateList("192.168.1.5:17321, 10.0.0.8:17321,192.168.1.5:17321")
                == ["192.168.1.5:17321", "10.0.0.8:17321"]
        )
    }

    @Test func newCandidatesLeadAndTheListStaysBounded() {
        let existing = (1...maxLinkCandidates).map { "10.0.0.\($0):17321" }
        let merged = mergeCandidates(fresh: ["192.168.1.7:17321"], existing: existing, limit: 3)
        #expect(merged == ["192.168.1.7:17321", "10.0.0.1:17321", "10.0.0.2:17321"])
        #expect(
            Array(mergeCandidates(fresh: ["192.168.1.7:17321"], existing: existing, limit: 3).prefix(2))
                == ["192.168.1.7:17321", "10.0.0.1:17321"]
        )
    }

    @Test func buildsBaseUrlsSafely() {
        #expect(baseUrlFor(host: "192.168.1.5", port: 17321) == "http://192.168.1.5:17321")
        #expect(baseUrlFor(host: "tm-hub.local.", port: 17321) == "http://tm-hub.local:17321")
        #expect(baseUrlFor(host: "", port: 17321) == nil)
        #expect(baseUrlFor(host: "user@evil", port: 17321) == nil)
        #expect(baseUrlFor(host: "192.168.1.5", port: 0) == nil)
    }

    @Test func mapsHubAddressesToCandidates() {
        #expect(
            candidatesForAddresses(["192.168.1.5", "10.0.0.8", "not-an-ip"], port: 17321)
                == ["192.168.1.5:17321", "10.0.0.8:17321"]
        )
    }
}

// MARK: - Edge cases beyond the Android tests

@Suite struct LinkCandidateEdgeTests {
    @Test func refusesNonCanonicalIpv4() {
        // Android accepts leading zeros; Apple's resolver would read them as octal.
        #expect(!isIpv4("010.0.0.1"))
        #expect(normalizeCandidate("192.168.001.005:17321") == nil)
        #expect(isIpv4(" 0.0.0.0 "))
        #expect(!isIpv4("1.2.3.4.5"))
        #expect(!isIpv4("١.٢.٣.٤"))
        #expect(!isIpv4("1.2.3.-4"))
        #expect(!isIpv4(""))
    }

    @Test func portPartRules() {
        #expect(normalizeCandidate("1.2.3.4 : 80") == "1.2.3.4:80")
        #expect(normalizeCandidate("1.2.3.4:080") == "1.2.3.4:80")
        #expect(normalizeCandidate("1.2.3.4:65535") == "1.2.3.4:65535")
        #expect(normalizeCandidate("1.2.3.4:65536") == nil)
        // An empty port part falls back, as on Android.
        #expect(normalizeCandidate("1.2.3.4:", fallbackPort: 9) == "1.2.3.4:9")
        #expect(normalizeCandidate("1.2.3.4:") == nil)
        // Android falls back to the default port here; the port refuses the candidate.
        #expect(normalizeCandidate("1.2.3.4:abc", fallbackPort: 9) == nil)
        #expect(normalizeCandidate("1.2.3.4:+80", fallbackPort: 9) == nil)
        #expect(normalizeCandidate("1.2.3.4:-80", fallbackPort: 9) == nil)
        #expect(normalizeCandidate("1.2.3.4:８０", fallbackPort: 9) == nil)
        #expect(normalizeCandidate("1.2.3.4:99999999999999999999999", fallbackPort: 9) == nil)
        #expect(normalizeCandidate("1.2.3.4", fallbackPort: 0) == nil)
        #expect(normalizeCandidate("1.2.3.4", fallbackPort: 70000) == nil)
        #expect(normalizeCandidate("[::1]:80") == nil)
        #expect(normalizeCandidate("   ") == nil)
    }

    @Test func normalizesHosts() {
        #expect(normalizeHost(" Studio-Mac.LOCAL.. ") == "studio-mac.local")
        #expect(normalizeHost("my_nas") == "my_nas")
        #expect(normalizeHost("0xdeadbeef-nas.local") == "0xdeadbeef-nas.local")
        #expect(normalizeHost("10.0.0.1") == "10.0.0.1")
        #expect(normalizeHost(String(repeating: "a", count: 253)) != nil)
        #expect(normalizeHost(String(repeating: "a", count: 254)) == nil)
        for bad in [
            "", ".", "-a", "a-", "a b", "a/b", "a:1", "[::1]", "http://a", "a@b", "a%2eb",
            "\u{212A}a.local", "é.local",
            // Read as numbers by inet_aton-style resolvers.
            "127.1", "134744072", "0x7f000001", "0x7f.0.0.1", "010.0.0.1", "1.2.3.4.5", "256.1.1.1", "1..2",
        ] {
            #expect(normalizeHost(bad) == nil, "\(bad)")
        }
    }

    @Test func candidateUrlsAndMergeBounds() {
        #expect(candidateUrl("10.0.0.1:80") == "http://10.0.0.1:80")
        #expect(candidateUrl("10.0.0.1") == nil)
        #expect(mergeCandidates(fresh: ["1.2.3.4:1"], existing: [], limit: -1).isEmpty)
        #expect(mergeCandidates(fresh: ["bogus", "1.2.3.4:1"], existing: ["1.2.3.4:1", "5.6.7.8:2"]) == ["1.2.3.4:1", "5.6.7.8:2"])
    }

    @Test func lastGoodUrlKeepsItsPath() {
        #expect(
            orderedBaseUrls(discovered: nil, lastGoodUrl: "https://hub.example/tm/", candidates: [])
                == ["https://hub.example/tm"]
        )
    }
}
