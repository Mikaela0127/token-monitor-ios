import Foundation
import Testing
@testable import TokenMonitorCore

@Suite struct RequestGateTests {
    @Test func pathSegmentsSplitBeforeDecoding() {
        #expect(RequestGate.decodedPathSegments("") == [])
        #expect(RequestGate.decodedPathSegments("/") == [""])
        #expect(RequestGate.decodedPathSegments("/api/stats") == ["api", "stats"])
        #expect(RequestGate.decodedPathSegments("/a%2Fb/c") == ["a/b", "c"])
        #expect(RequestGate.decodedPathSegments("/a%zz") == nil)
        #expect(RequestGate.decodedPathSegments("api/stats") == nil)
        #expect(RequestGate.decodedPathSegments("/caf\u{E9}") == nil)
    }

    @Test func redactionKeepsTheOriginOnly() {
        #expect(RequestGate.redact(scheme: "https", host: "hub.example", port: nil) == "https://hub.example/...")
        #expect(RequestGate.redact(scheme: "http", host: "fd00::1", port: 17321) == "http://[fd00::1]:17321/...")
    }

    @Test func checkUsesOneParseForCheckAndRequest() throws {
        let checked = try RequestGate.check(method: "GET", url: "HTTP://[FD00::1]:17321/api/stats", credential: true)
        #expect(checked.scheme == "http")
        #expect(checked.host == "FD00::1")
        #expect(checked.url.absoluteString == "HTTP://[FD00::1]:17321/api/stats")
        #expect(checked.redacted == "http://[FD00::1]:17321/...")
    }

    @Test func checkRefusesWithoutLeakingTheUrl() {
        #expect(throws: HubClientError.credentialRefused(redactedURL: "https://hub.example/...")) {
            try RequestGate.check(method: "GET", url: "https://u:topsecret@hub.example/api/stats", credential: true)
        }
        #expect(throws: HubClientError.invalidURL) {
            try RequestGate.check(method: "GET", url: "not a url", credential: false)
        }
        #expect(throws: HubClientError.invalidURL) {
            try RequestGate.check(method: "GET", url: "file:///api/stats", credential: false)
        }
        // Without a credential, user info is passed through (as on Android).
        #expect((try? RequestGate.check(method: "GET", url: "https://u:p@hub.example/x", credential: false)) != nil)
    }

    @Test func errorDescriptionsShowOnlyTheRedactedUrl() {
        let refused = HubClientError.credentialRefused(redactedURL: "https://hub.example/...")
        #expect(refused.description == "credential not sent to https://hub.example/...")
        let transport = HubClientError.transport(code: .timedOut, redactedURL: "http://nas:1/...")
        #expect(transport.localizedDescription == "request to http://nas:1/... failed (URLError -1001)")
    }
}

@Suite struct LocalRouteTests {
    private func address(_ literal: String, scope: UInt32 = 0) -> ResolvedAddress {
        ResolvedAddress(bytes: CredentialPolicy.parseIPAddress(literal)!, scopeID: scope)
    }

    @Test func localAddressesComeFirstInStableOrder() {
        let ordered = LocalRoute.orderLocalFirst([
            address("2001:db8::1"), address("192.168.1.4"), address("8.8.8.8"), address("fd00::2"),
        ])
        #expect(ordered == [address("192.168.1.4"), address("fd00::2"), address("2001:db8::1"), address("8.8.8.8")])
    }

    @Test func urlHostFormatsLiterals() {
        #expect(address("10.0.0.2").urlHost == "10.0.0.2")
        #expect(address("fd00:0:0::0:1").urlHost == "[fd00::1]")
        let loopback = if_nametoindex("lo0")
        if loopback != 0 {
            #expect(address("fe80::1", scope: loopback).urlHost == "[fe80::1%25lo0]")
        }
        #expect(address("fe80::1", scope: 0xFFFF_FFF0).urlHost == nil)
        #expect(ResolvedAddress(bytes: [1, 2, 3]).urlHost == nil)
    }

    @Test func directUrlKeepsPortPathAndQuery() throws {
        let checked = try RequestGate.check(method: "GET", url: "http://nas.lan:17321/p/api/history?d=1", credential: true)
        let url = LocalRoute.directURL(checked, addresses: [address("8.8.8.8"), address("172.16.0.9")])
        #expect(url?.absoluteString == "http://172.16.0.9:17321/p/api/history?d=1")
        #expect(LocalRoute.directURL(checked, addresses: [address("8.8.8.8"), address("::ffff:10.0.0.1")]) == nil)
        #expect(LocalRoute.directURL(checked, addresses: []) == nil)
    }

    @Test func directUrlCarriesTheZoneOfALinkLocalAddress() throws {
        let loopback = if_nametoindex("lo0")
        try #require(loopback != 0)
        let checked = try RequestGate.check(method: "GET", url: "http://nas.local:17321/api/stats", credential: true)
        let url = LocalRoute.directURL(checked, addresses: [address("2001:db8::1"), address("fe80::1", scope: loopback)])
        #expect(url?.absoluteString == "http://[fe80::1%25lo0]:17321/api/stats")
    }

    @Test func systemResolverReturnsLiteralsUnmapped() async throws {
        let v4 = try await SystemResolver().resolve("127.0.0.1")
        #expect(v4 == [ResolvedAddress(bytes: [127, 0, 0, 1])])
        let v6 = try await SystemResolver().resolve("::1")
        #expect(v6 == [ResolvedAddress(bytes: Array(repeating: 0, count: 15) + [1])])
    }

    @Test func deadlineReturnsTheResultOrTimesOut() async throws {
        #expect(try await withDeadline(5) { 42 } == 42)
        let start = Date()
        do {
            _ = try await withDeadline(0.1) { try await StalledResolver().resolve("x") }
            Issue.record("expected a timeout")
        } catch {
            #expect((error as? URLError)?.code == .timedOut)
        }
        #expect(Date().timeIntervalSince(start) < 2)
    }

    @Test func nanosecondsAreClamped() {
        #expect(nanoseconds(0.5) == 500_000_000)
        #expect(nanoseconds(-1) == 0)
        #expect(nanoseconds(.nan) == 0)
        #expect(nanoseconds(.infinity) == 365 * 24 * 60 * 60 * 1_000_000_000)
    }

    @Test func deadlineInAnAlreadyCancelledTaskThrowsAtOnce() async throws {
        let start = Date()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await withDeadline(30) { try await StalledResolver().resolve("x") }
        }
        do {
            _ = try await task.value
            Issue.record("expected cancellation")
        } catch {
            #expect(error is CancellationError)
        }
        #expect(Date().timeIntervalSince(start) < 2)
    }
}

@Suite struct SseLineSplitterTests {
    @Test func splitsAtLineFeedsOnly() {
        var splitter = SseLineSplitter()
        var out: [String] = []
        for byte in Array("a€\r\nb\rc\n".utf8) {
            if let line = splitter.push(byte) { out.append(line) }
        }
        #expect(out == ["a€\r\n", "b\rc\n"])
        #expect(splitter.finish() == nil)
    }

    @Test func multiByteCharacterSplitAcrossPushesStaysIntact() {
        var splitter = SseLineSplitter()
        let bytes = Array("data: 日本\n".utf8)
        var out: [String] = []
        for byte in bytes { if let line = splitter.push(byte) { out.append(line) } }
        #expect(out == ["data: 日本\n"])
    }

    @Test func finishReturnsTheUnterminatedRest() {
        var splitter = SseLineSplitter()
        for byte in Array("tail".utf8) { _ = splitter.push(byte) }
        #expect(splitter.finish() == "tail\n")
        #expect(splitter.finish() == nil)
    }
}
