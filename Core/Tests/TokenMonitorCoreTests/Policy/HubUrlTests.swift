import Testing
@testable import TokenMonitorCore

// MARK: - Ported from HubUrlTest.kt

@Suite struct HubUrlTests {
    @Test func acceptsHttpAndHttpsOrigins() {
        #expect(
            normalizeHubUrl(" https://token-monitor-hub.example.workers.dev/ ")
                == "https://token-monitor-hub.example.workers.dev"
        )
        #expect(normalizeHubUrl("http://192.168.1.4:17321") == "http://192.168.1.4:17321")
    }

    @Test func rejectsSecretsInTheUrl() {
        #expect(normalizeHubUrl("https://hub.example/api/stats?secret=nope") == nil)
        #expect(normalizeHubUrl("https://user:secret@hub.example") == nil)
        #expect(normalizeHubUrl("ftp://hub.example") == nil)
        #expect(normalizeHubUrl("") == nil)
    }
}

// MARK: - Edge cases beyond the Android tests

@Suite struct HubUrlEdgeTests {
    @Test func keepsTheAuthorityAndPathAsTyped() {
        #expect(normalizeHubUrl("HTTPS://Hub.Example.COM/Tm/") == "https://Hub.Example.COM/Tm")
        #expect(normalizeHubUrl("https://hub.example:443") == "https://hub.example:443")
        #expect(normalizeHubUrl("http://nas:17321/") == "http://nas:17321")
        #expect(normalizeHubUrl("http://[fd00::1]:17321/") == "http://[fd00::1]:17321")
        #expect(normalizeHubUrl("http://[FD00::1]") == "http://[FD00::1]")
        #expect(normalizeHubUrl("https://hub.example.") == "https://hub.example.")
        #expect(normalizeHubUrl("https://hub.example/a/b///") == "https://hub.example/a/b")
        #expect(normalizeHubUrl("https://hub.example///") == "https://hub.example")
        #expect(normalizeHubUrl("https://hub.example//x") == "https://hub.example//x")
        #expect(normalizeHubUrl("https://hub.example/...") == "https://hub.example/...")
        #expect(normalizeHubUrl("https://hub.example/a;b=c,d") == "https://hub.example/a;b=c,d")
        #expect(normalizeHubUrl("https://3dprinter") == "https://3dprinter")
        #expect(normalizeHubUrl("https://a-b.example") == "https://a-b.example")
    }

    @Test func emptyQueryIsDroppedButAnyFragmentIsRefused() {
        #expect(normalizeHubUrl("https://hub.example?") == "https://hub.example")
        #expect(normalizeHubUrl("https://hub.example/tm/?") == "https://hub.example/tm")
        #expect(normalizeHubUrl("https://hub.example??") == nil)
        #expect(normalizeHubUrl("https://hub.example#") == nil)
        #expect(normalizeHubUrl("https://hub.example/#x") == nil)
        #expect(normalizeHubUrl("https://hub.example?#") == nil)
        #expect(normalizeHubUrl("https://hub.example?a#") == nil)
    }

    @Test func trimsWhitespaceLikeKotlin() {
        #expect(normalizeHubUrl("\t\nhttps://hub.example\r\n") == "https://hub.example")
        #expect(normalizeHubUrl("\u{A0}https://hub.example\u{2003}") == "https://hub.example")
        #expect(normalizeHubUrl("\u{1C}https://hub.example\u{1F}") == "https://hub.example")
        #expect(normalizeHubUrl("   ") == nil)
        // NEL is not whitespace to Kotlin's trim(), and a control character in a URL.
        #expect(normalizeHubUrl("https://hub.example\u{85}") == nil)
        #expect(normalizeHubUrl("https://hub.example\u{0}") == nil)
    }

    @Test func needsAnHttpSchemeAndAnAuthority() {
        #expect(normalizeHubUrl("hub.example") == nil)
        #expect(normalizeHubUrl("hub.example:17321") == nil)
        #expect(normalizeHubUrl("localhost:17321") == nil)
        #expect(normalizeHubUrl("//hub.example") == nil)
        #expect(normalizeHubUrl("/x:y") == nil)
        #expect(normalizeHubUrl("http:hub.example") == nil)
        #expect(normalizeHubUrl("http:/hub.example") == nil)
        #expect(normalizeHubUrl("http://") == nil)
        #expect(normalizeHubUrl("http:///x") == nil)
        #expect(normalizeHubUrl("http://?") == nil)
        #expect(normalizeHubUrl("ws://hub.example") == nil)
        #expect(normalizeHubUrl("javascript:alert(1)") == nil)
        #expect(normalizeHubUrl("file:///etc/hosts") == nil)
        #expect(normalizeHubUrl("httpx://hub.example") == nil)
    }

    @Test func refusesUserInfo() {
        #expect(normalizeHubUrl("https://user@hub.example") == nil)
        #expect(normalizeHubUrl("https://:secret@hub.example") == nil)
        // Stricter than Android, which accepts an empty user info.
        #expect(normalizeHubUrl("https://@hub.example") == nil)
        #expect(normalizeHubUrl("https://hub.example@evil.example") == nil)
    }

    @Test func hostGrammar() {
        #expect(normalizeHubUrl("https://hub..example") == nil)
        #expect(normalizeHubUrl("https://.hub.example") == nil)
        #expect(normalizeHubUrl("https://hub.example..") == nil)
        #expect(normalizeHubUrl("https://.") == nil)
        #expect(normalizeHubUrl("https://-hub.example") == nil)
        #expect(normalizeHubUrl("https://hub-.example") == nil)
        #expect(normalizeHubUrl("https://my_host") == nil)
        #expect(normalizeHubUrl("https://a.1b") == nil)
        #expect(normalizeHubUrl("https://hub example") == nil)
        #expect(normalizeHubUrl("https://hub\\.example") == nil)
        #expect(normalizeHubUrl("https://b\u{FC}ro.example") == nil)
        #expect(normalizeHubUrl("https://xn--bro-hoa.example") == "https://xn--bro-hoa.example")
    }

    @Test func numericHostsMustBeStrict() {
        #expect(normalizeHubUrl("http://10.0.0.1") == "http://10.0.0.1")
        #expect(normalizeHubUrl("http://1.2.3") == nil)
        #expect(normalizeHubUrl("http://1.2.3.4.5") == nil)
        #expect(normalizeHubUrl("http://256.1.1.1") == nil)
        #expect(normalizeHubUrl("http://192.168.1.1.") == nil)
        // Stricter than Android: leading zeros, single numbers and hex labels.
        #expect(normalizeHubUrl("http://010.0.0.1") == nil)
        #expect(normalizeHubUrl("http://134744072") == nil)
        #expect(normalizeHubUrl("http://0x7f000001") == nil)
        #expect(normalizeHubUrl("http://0X7F.example") == nil)
    }

    @Test func ipv6Literals() {
        #expect(normalizeHubUrl("http://[::1]:17321") == "http://[::1]:17321")
        #expect(normalizeHubUrl("http://[fe80::1]") == "http://[fe80::1]")
        #expect(normalizeHubUrl("http://[::1") == nil)
        #expect(normalizeHubUrl("http://::1") == nil)
        #expect(normalizeHubUrl("http://[]") == nil)
        #expect(normalizeHubUrl("http://[fd00::1]x") == nil)
        #expect(normalizeHubUrl("http://[fd00::1]]") == nil)
        #expect(normalizeHubUrl("http://[fd00:zz::1]") == nil)
        #expect(normalizeHubUrl("http://[localhost]") == nil)
        #expect(normalizeHubUrl("http://[127.0.0.1]") == nil)
        // Stricter than Android: zone ids.
        #expect(normalizeHubUrl("http://[fe80::1%25en0]") == nil)
        #expect(normalizeHubUrl("http://[fe80::1%en0]") == nil)
    }

    @Test func ports() {
        #expect(normalizeHubUrl("http://nas:1") == "http://nas:1")
        #expect(normalizeHubUrl("http://nas:65535") == "http://nas:65535")
        #expect(normalizeHubUrl("http://nas:abc") == nil)
        #expect(normalizeHubUrl("http://nas:17321:1") == nil)
        #expect(normalizeHubUrl("http://nas:-1") == nil)
        #expect(normalizeHubUrl("http://nas:+80") == nil)
        // Stricter than Android: empty, zero and out-of-range ports.
        #expect(normalizeHubUrl("http://nas:") == nil)
        #expect(normalizeHubUrl("http://nas:0") == nil)
        #expect(normalizeHubUrl("http://nas:65536") == nil)
        #expect(normalizeHubUrl("http://nas:999999") == nil)
    }

    @Test func pathCharacters() {
        #expect(normalizeHubUrl("https://hub.example/a b") == nil)
        #expect(normalizeHubUrl("https://hub.example/a\\b") == nil)
        #expect(normalizeHubUrl("https://hub.example/a|b") == nil)
        #expect(normalizeHubUrl("https://hub.example/a[b]") == nil)
        #expect(normalizeHubUrl("https://hub.example/a\"b") == nil)
        #expect(normalizeHubUrl("https://hub.example/a\tb") == nil)
        // Stricter than Android: escapes (Android decodes them into the result), non-ASCII
        // characters and dot segments.
        #expect(normalizeHubUrl("https://hub.example/a%20b") == nil)
        #expect(normalizeHubUrl("https://hub.example/x%3Fy") == nil)
        #expect(normalizeHubUrl("https://hub.example/%2e%2e/api") == nil)
        #expect(normalizeHubUrl("https://hub.example/\u{FC}ber") == nil)
        #expect(normalizeHubUrl("https://hub.example/./api") == nil)
        #expect(normalizeHubUrl("https://hub.example/tm/..") == nil)
        #expect(normalizeHubUrl("https://hub.example/tm/../") == nil)
    }

    @Test func resultIsAcceptedAgain() {
        let inputs = [
            " https://token-monitor-hub.example.workers.dev/ ", "http://192.168.1.4:17321",
            "HTTPS://Hub.Example.COM/Tm/", "http://[fd00::1]:17321/", "https://hub.example?",
        ]
        for input in inputs {
            let once = normalizeHubUrl(input)
            #expect(once != nil, "\(input)")
            #expect(once.flatMap(normalizeHubUrl) == once, "\(input)")
        }
    }
}
