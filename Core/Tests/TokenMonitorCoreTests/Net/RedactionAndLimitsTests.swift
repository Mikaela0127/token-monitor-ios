import Foundation
import Testing
@testable import TokenMonitorCore

private let token = "tmk_redactionCheckValue123"

private func rendered(_ value: Any) -> [String] {
    var dumped = ""
    dump(value, to: &dumped)
    return [String(describing: value), String(reflecting: value), "\(value)", dumped]
}

@Suite struct RedactionAndLimitsTests {
    @Test func rawNeverShowsItsBody() {
        let raw = HubClient.Raw(status: 200, body: "{\"token\":\"\(token)\"}")
        for text in rendered(raw) {
            #expect(!text.contains(token), "Raw leaks its body: \(text)")
        }
        #expect(raw.description == "Raw(status: 200, body: <\(raw.body.utf8.count) bytes>)")
        // The body itself is still there for the caller.
        #expect(raw.body.contains(token))
    }

    @Test func boundCredentialNeverShowsTheSecret() throws {
        let store = InMemorySecureStore()
        #expect(store.write(secret: token, url: "https://hub.example"))
        let bound = try #require(store.readBound())
        #expect(bound.url == "https://hub.example")
        #expect(bound.secret == token)
        for text in rendered(bound) {
            #expect(!text.contains(token), "BoundCredential leaks the secret: \(text)")
        }
    }

    @Test func bracketsOnlyAroundIPv6Literals() {
        #expect(RequestGate.checkedHost("[::1]") == "::1")
        #expect(RequestGate.checkedHost("[fe80::1%25en0]") == "fe80::1%25en0")
        #expect(RequestGate.checkedHost("hub.example") == "hub.example")
        // RFC 3986 IPvFuture: URLComponents would read the bare name.
        #expect(RequestGate.checkedHost("[v1.myhub.local]") == nil)
        #expect(RequestGate.checkedHost("[]") == nil)
        #expect(RequestGate.checkedHost("[") == nil)
        #expect(RequestGate.checkedHost("[::1") == nil)
        #expect(RequestGate.checkedHost("a]b") == nil)
        #expect(RequestGate.checkedHost("") == nil)
    }

    @Test func percentOnlyIntroducesAnIPv6Zone() {
        #expect(RequestGate.checkedHost("%D0%B0pple.com") == nil)
        #expect(RequestGate.checkedHost("hub%2Eexample") == nil)
        #expect(RequestGate.checkedHost("[fe80::1%en0]") == nil)
        #expect(RequestGate.checkedHost("[fe80::1%25en0%25x]") == nil)
    }

    @Test func checkRefusesUnusualHostsForEveryRequest() {
        for url in ["http://[v1.myhub.local]:3000/api/stats", "https://%D0%B0pple.com/api/stats"] {
            #expect(throws: HubClientError.invalidURL) {
                _ = try RequestGate.check(method: "GET", url: url, credential: false)
            }
        }
    }

    @Test func sendableCredentialIsPrintableAsciiWithoutSpace() {
        #expect(HubClient.isSendableCredential("abc-DEF_123.~+/="))
        #expect(HubClient.isSendableCredential(token))
        #expect(!HubClient.isSendableCredential(""))
        for bad in ["a b", "a\r\nX-Evil: 1", "a\tb", "\u{201C}quoted\u{201D}", "caf\u{E9}", "a\u{0}b", "a\u{7F}"] {
            #expect(!HubClient.isSendableCredential(bad), "accepted \(bad.debugDescription)")
        }
    }

    @Test func sseLineSplitterStopsAtTheCap() {
        var splitter = SseLineSplitter()
        for _ in 0..<SseLineSplitter.maxLineBytes {
            #expect(splitter.push(0x61) == nil)
        }
        #expect(!splitter.overflowed)
        #expect(splitter.push(0x61) == nil)
        #expect(splitter.overflowed)
        // Nothing comes out after an overflow, not even at a line end or the stream end.
        #expect(splitter.push(0x0A) == nil)
        #expect(splitter.finish() == nil)
    }

    @Test func sseLineSplitterAcceptsALineAtTheCap() {
        var splitter = SseLineSplitter()
        for _ in 0..<(SseLineSplitter.maxLineBytes - 1) { _ = splitter.push(0x61) }
        let line = splitter.push(0x0A)
        #expect(line?.utf8.count == SseLineSplitter.maxLineBytes)
        #expect(!splitter.overflowed)
    }
}

extension HubClientTests {
    @Test func unsendableCredentialIsRefusedBeforeAnythingIsSent() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let client = HubClient(configuration: StubServer.configuration(), resolver: FakeResolver([:]))
        for secret in ["line\r\nX-Evil: 1", "\u{201C}smart\u{201D}", "with space", ""] {
            if !secret.isEmpty {
                do {
                    _ = try await client.get("https://hub.example/api/stats", secret: secret)
                    Issue.record("expected invalidCredential")
                } catch {
                    #expect(error as? HubClientError == .invalidCredential)
                    #expect(!String(describing: error).contains(secret))
                }
            }
            var iterator = client.stream("https://hub.example/api/stats/stream", secret: secret).makeAsyncIterator()
            do {
                _ = try await iterator.next()
                Issue.record("expected invalidCredential from the stream")
            } catch {
                #expect(error as? HubClientError == .invalidCredential)
            }
        }
        #expect(StubServer.shared.requests.isEmpty)
    }
}
