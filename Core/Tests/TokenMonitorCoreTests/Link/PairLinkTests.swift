import Foundation
import Testing
@testable import TokenMonitorCore

private let hubId = "0123456789abcdef"
private let base = "tokenmonitor://pair?id=\(hubId)&code=123456&host=192.168.1.5&port=17321"

// MARK: - Ported from PairLinkTest.kt

@Suite struct PairLinkTests {
    @Test func parsesTheContractLink() throws {
        let link = "tokenmonitor://pair?v=1&id=\(hubId)&name=Studio%20Mac&code=123456"
            + "&host=192.168.1.5&port=17321&addrs=192.168.1.5%3A17321%2C10.0.0.8%3A17321"
        let parsed = try #require(parsePairLink(link))
        #expect(parsed.hubId == hubId)
        #expect(parsed.hubName == "Studio Mac")
        #expect(parsed.code == "123456")
        #expect(parsed.host == "192.168.1.5")
        #expect(parsed.port == 17321)
        #expect(parsed.candidates == ["192.168.1.5:17321", "10.0.0.8:17321"])
    }

    @Test func acceptsParametersInAnyOrderAndIgnoresUnknownOnes() throws {
        let link = "TOKENMONITOR://pair?code=000123&port=8080&extra=1&host=hub.local"
            + "&id=\(hubId)&name=Desk&v=1"
        let parsed = try #require(parsePairLink(link))
        #expect(parsed.code == "000123")
        #expect(parsed.port == 8080)
        #expect(parsed.host == "hub.local")
        #expect(parsed.hubName == "Desk")
        #expect(parsed.candidates.isEmpty)
    }

    @Test func toleratesMissingOptionalFields() throws {
        let parsed = try #require(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=123456&host=192.168.1.5&port=17321"))
        #expect(parsed.hubName == "Token Monitor")
        #expect(parsed.candidates.isEmpty)
    }

    @Test func rejectsHttpAndHttpsLinks() {
        #expect(parsePairLink("http://192.168.1.5:17321/pair?id=\(hubId)&code=123456") == nil)
        #expect(parsePairLink("https://pair?id=\(hubId)&code=123456") == nil)
    }

    @Test func rejectsMissingOrInvalidFields() {
        #expect(parsePairLink("") == nil)
        #expect(parsePairLink("tokenmonitor://pair?id=\(hubId)&host=192.168.1.5&port=17321") == nil)
        #expect(parsePairLink("tokenmonitor://pair?code=12345&host=192.168.1.5&port=17321&id=\(hubId)") == nil)
        #expect(parsePairLink("tokenmonitor://pair?code=123456&host=192.168.1.5&port=17321") == nil)
        #expect(parsePairLink("tokenmonitor://pair?id=nothex&code=123456&host=192.168.1.5&port=17321") == nil)
        #expect(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=123456&host=192.168.1.5&port=nope") == nil)
        #expect(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=123456&host=192.168.1.5&port=0") == nil)
        #expect(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=123456&port=17321") == nil)
        #expect(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=123456&host=192.168.1.5&port=17321&v=2") == nil)
    }

    @Test func rejectsLinksWithBadHosts() {
        #expect(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=123456&host=user%40evil&port=17321") == nil)
        #expect(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=123456&host=192.168.1.5%2Fapi&port=17321") == nil)
    }

    @Test func decodesEachValueExactlyOnceAndKeepsPlusLiteral() throws {
        let once = try #require(parsePairLink(base + "&name=Studio%2BOne%20%25%20Done"))
        #expect(once.hubName == "Studio+One % Done")
        let twice = try #require(parsePairLink(base + "&name=Studio%2520Mac"))
        #expect(twice.hubName == "Studio%20Mac")
        let plus = try #require(parsePairLink(base + "&name=Studio+Mac"))
        #expect(plus.hubName == "Studio+Mac")
    }

    @Test func keepsLeadingZerosInThePairingCode() throws {
        let parsed = try #require(parsePairLink("tokenmonitor://pair?id=\(hubId)&code=000042&host=192.168.1.5&port=17321"))
        #expect(parsed.code == "000042")
    }

    @Test func dropsInvalidCandidates() throws {
        let parsed = try #require(parsePairLink(base + "&addrs=192.168.1.5%3A17321%2Cbogus%2C10.0.0.8"))
        #expect(parsed.candidates == ["192.168.1.5:17321", "10.0.0.8:17321"])
    }
}

// MARK: - Edge cases beyond the Android tests

@Suite struct PairLinkEdgeTests {
    @Test func firstOfRepeatedParametersWins() throws {
        let parsed = try #require(parsePairLink(base + "&port=1&host=evil.example&code=999999&name=A&name=B"))
        #expect(parsed.port == 17321)
        #expect(parsed.host == "192.168.1.5")
        #expect(parsed.code == "123456")
        #expect(parsed.hubName == "A")
        // A repeated version parameter: only the first counts.
        #expect(parsePairLink(base + "&v=2&v=1") == nil)
        #expect(parsePairLink(base + "&v=1&v=2") != nil)
    }

    @Test func keysAreDecodedAndEmptyPartsSkipped() throws {
        let parsed = try #require(parsePairLink("tokenmonitor://pair?&&%69d=\(hubId)&code=123456&&host=192.168.1.5&port=17321&flag"))
        #expect(parsed.hubId == hubId)
        // A key without '=' has an empty value.
        #expect(parsePairLink(base.replacingOccurrences(of: "code=123456", with: "code")) == nil)
        // Only the first '=' separates; the rest belongs to the value.
        let name = try #require(parsePairLink(base + "&name=a=b"))
        #expect(name.hubName == "a=b")
    }

    @Test func trimsTheLinkAndValues() throws {
        let parsed = try #require(parsePairLink("  \n" + base.replacingOccurrences(of: "port=17321", with: "port=%2017321%20") + "&code=1 \t"))
        #expect(parsed.port == 17321)
        let code = try #require(parsePairLink(base.replacingOccurrences(of: "code=123456", with: "code=%20123456%09")))
        #expect(code.code == "123456")
    }

    @Test func versionMustBeExactlyOne() {
        #expect(parsePairLink(base + "&v=1") != nil)
        #expect(parsePairLink(base + "&v=") == nil)
        #expect(parsePairLink(base + "&v=01") == nil)
        #expect(parsePairLink(base + "&v=%201") == nil)
    }

    @Test func refusesOtherShapes() {
        let query = "?id=\(hubId)&code=123456&host=192.168.1.5&port=17321"
        for bad in [
            "tokenmonitor:pair" + query,
            "tokenmonitor:/pair" + query,
            "tokenmonitor:///pair" + query,
            "tokenmonitor://pair/" + query,
            "tokenmonitor://pair/x" + query,
            "tokenmonitor://pair:80" + query,
            "tokenmonitor://user@pair" + query,
            "tokenmonitor://p%61ir" + query,
            "tokenmonitor://pairs" + query,
            "tokenmonitor://other" + query,
            "tokenmonitor2://pair" + query,
            "tokenmonitor://pair" + query + "#frag",
            "tokenmonitor://pair" + query + "#",
            "tokenmonitor://pair" + query + "&name=Caf%C3%A9 Mac",
            "tokenmonitor://pair" + query + "&name=Café",
            "tokenmonitor://pair" + query + "&name=%zz",
            "tokenmonitor://pair" + query + "&name=%4",
            "tokenmonitor://pair" + query + "&name=%",
            "tokenmonitor://pair" + query + "&name=a\"b",
            "tokenmonitor://pair" + query + "&name=a<b>",
            "tokenmonitor://pair" + query + "&name=a|b",
            "tokenmonitor://pair" + query + "&name=a\\b",
            "tokenmonitor://pair" + query + "&name={x}",
            "tokenmonitor://pair" + query + "&name=a^b`",
            "tokenmonitor://pair" + query + "&name=a\u{7F}",
            "tokenmonitor://pair",
            "tokenmonitor://pair?",
        ] {
            #expect(parsePairLink(bad) == nil, "\(bad)")
        }
    }

    @Test func acceptsReservedQueryCharacters() throws {
        let parsed = try #require(parsePairLink(base + "&name=a;b/c?d:e@f$g,h[i]!~*'()"))
        #expect(parsed.hubName == "a;b/c?d:e@f$g,h[i]!~*'()")
        let mixedCase = try #require(parsePairLink(base.replacingOccurrences(of: "tokenmonitor://pair", with: "TokenMonitor://PAIR")))
        #expect(mixedCase.hubId == hubId)
    }

    @Test func refusesNumericLookingHostsAndPorts() {
        #expect(parsePairLink(base.replacingOccurrences(of: "host=192.168.1.5", with: "host=127.1")) == nil)
        #expect(parsePairLink(base.replacingOccurrences(of: "host=192.168.1.5", with: "host=0x7f000001")) == nil)
        #expect(parsePairLink(base.replacingOccurrences(of: "host=192.168.1.5", with: "host=192.168.001.005")) == nil)
        #expect(parsePairLink(base.replacingOccurrences(of: "port=17321", with: "port=%2B17321")) == nil)
        #expect(parsePairLink(base.replacingOccurrences(of: "port=17321", with: "port=%EF%BC%91")) == nil)
        #expect(parsePairLink(base.replacingOccurrences(of: "port=17321", with: "port=65536")) == nil)
        #expect(parsePairLink(base.replacingOccurrences(of: "port=17321", with: "port=")) == nil)
        #expect(parsePairLink(base.replacingOccurrences(of: "port=17321", with: "port=017321"))?.port == 17321)
    }

    @Test func decodesUtf8AndCleansTheName() throws {
        let parsed = try #require(parsePairLink(base + "&name=Caf%C3%A9%E2%80%AE%0AMac"))
        #expect(Array(parsed.hubName.unicodeScalars) == Array("Caf\u{E9} Mac".unicodeScalars))
        let malformed = try #require(parsePairLink(base + "&name=a%C3b"))
        #expect(parsed.hubName != malformed.hubName)
        #expect(Array(malformed.hubName.unicodeScalars) == Array("a\u{FFFD}b".unicodeScalars))
        let blank = try #require(parsePairLink(base + "&name=%E2%80%8B%20"))
        #expect(blank.hubName == "Token Monitor")
    }

    @Test func codeIsRedactedInDescriptions() throws {
        let parsed = try #require(parsePairLink(base.replacingOccurrences(of: "code=123456", with: "code=987654")))
        var dumped = ""
        dump(parsed, to: &dumped)
        for text in [String(describing: parsed), String(reflecting: parsed), "\(parsed)", dumped] {
            #expect(!text.contains("987654"))
        }
    }
}
