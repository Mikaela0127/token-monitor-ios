import Foundation
import Testing
@testable import TokenMonitorCore

private let secret = "s3cret-Value-42"
// Like the hub. Without a content type URLSession holds the response back for MIME
// sniffing until 512 bytes arrive, which a short event never reaches.
private let sseHeaders = ["Content-Type": "text/event-stream"]

private func freshnessEvent(_ updatedAt: String) -> String {
    "event: freshness\ndata: {\"stats\":{\"updatedAt\":\"\(updatedAt)\",\"devices\":[]}}\n\n"
}

private func expectSafe(_ error: any Error, sourceSnippets: [String] = []) {
    let texts = [String(describing: error), error.localizedDescription, "\(error)"]
    for text in texts {
        #expect(!text.contains(secret), "error text leaks the secret: \(text)")
        for snippet in sourceSnippets {
            #expect(!text.contains(snippet), "error text leaks \(snippet): \(text)")
        }
    }
}

/// Runs `body` and returns the error it threw, recording an issue if it did not throw.
private func thrownError(_ body: () async throws -> Void) async -> (any Error)? {
    do {
        try await body()
        Issue.record("expected an error")
        return nil
    } catch {
        return error
    }
}

/// All tests share the global URLProtocol stub, so they run one at a time.
@Suite(.serialized) struct HubClientTests {
    private func client(_ resolver: FakeResolver = FakeResolver([:])) -> HubClient {
        HubClient(configuration: StubServer.configuration(), resolver: resolver)
    }

    // MARK: Credential gate

    @Test func httpsReadEndpointCarriesTheBearerHeaderUnchanged() async throws {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data("{\"ok\":1}".utf8)]) }
        let resolver = FakeResolver(["hub.example": ["192.168.1.4"]])
        let raw = try await client(resolver).get("https://hub.example/base/api/stats", secret: secret)
        #expect(raw == HubClient.Raw(status: 200, body: "{\"ok\":1}"))
        let request = try #require(StubServer.shared.requests.first)
        #expect(request.url.absoluteString == "https://hub.example/base/api/stats")
        #expect(request.header("Authorization") == "Bearer \(secret)")
        #expect(request.header("Accept") == "application/json")
        #expect(request.header("User-Agent") == "TokenMonitorRemote/0.1")
        // https uses normal resolution: the client does not resolve it itself.
        #expect(resolver.queries.isEmpty)
    }

    @Test func noHeaderWithoutASecret() async throws {
        StubServer.shared.reset { _ in .response(status: 204) }
        _ = try await client().get("https://hub.example/anything/else", secret: nil)
        _ = try await client().getQuick("http://hub.example.com/api/stats", secret: "")
        let requests = StubServer.shared.requests
        #expect(requests.count == 2)
        #expect(requests.allSatisfy { $0.header("Authorization") == nil })
        // Plain http without a credential is not rerouted.
        #expect(requests[1].url.absoluteString == "http://hub.example.com/api/stats")
    }

    @Test(arguments: [
        "https://hub.example/api/config",
        "https://hub.example/api/stats/../config",
        "https://hub.example/api/stats%2F..%2Fconfig",
        "https://hub.example/",
        "https://user:pw@hub.example/api/stats",
        "https://@hub.example/api/stats",
        "http://hub.example.com/api/stats",
        "http://8.8.8.8/api/stats",
        "ftp://hub.example/api/stats",
    ])
    func credentialRefusedBeforeAnythingIsSent(url: String) async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let resolver = FakeResolver(["hub.example.com": ["192.168.1.4"], "8.8.8.8": ["8.8.8.8"]])
        let error = await thrownError { _ = try await client(resolver).get(url, secret: secret) }
        if url.hasPrefix("ftp:") {
            #expect(error as? HubClientError == .invalidURL)
        } else {
            guard case .credentialRefused(let redacted)? = error as? HubClientError else {
                Issue.record("expected credentialRefused, got \(String(describing: error))")
                return
            }
            #expect(redacted.hasSuffix("/..."))
        }
        if let error { expectSafe(error, sourceSnippets: ["api/", "config", "pw"]) }
        #expect(StubServer.shared.requests.isEmpty)
        #expect(resolver.queries.isEmpty)
    }

    @Test func postNeverCarriesTheCredential() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let error = await thrownError {
            _ = try await client().postJson("https://hub.example/api/stats", body: "{}", secret: secret)
        }
        #expect(error as? HubClientError == .credentialRefused(redactedURL: "https://hub.example/..."))
        #expect(StubServer.shared.requests.isEmpty)
    }

    @Test func postJsonWithoutCredentialSendsTheBody() async throws {
        StubServer.shared.reset { _ in .response(status: 201, chunks: [Data("{\"token\":\"t\"}".utf8)]) }
        let raw = try await client().postJson("https://hub.example/api/pair", body: "{\"code\":\"123\"}")
        #expect(raw.status == 201)
        let request = try #require(StubServer.shared.requests.first)
        #expect(request.method == "POST")
        #expect(request.body == Data("{\"code\":\"123\"}".utf8))
        #expect(request.header("Content-Type") == "application/json; charset=utf-8")
        #expect(request.header("Authorization") == nil)
    }

    @Test func nonSuccessStatusIsReturnedNotThrown() async throws {
        StubServer.shared.reset { _ in .response(status: 503, chunks: [Data("{\"error\":\"secret_required\"}".utf8)]) }
        let raw = try await client().get("https://hub.example/api/stats", secret: secret)
        #expect(raw == HubClient.Raw(status: 503, body: "{\"error\":\"secret_required\"}"))
    }

    // MARK: Redirects

    @Test func redirectsAreNeverFollowed() async throws {
        StubServer.shared.reset { request in
            request.url?.host == "hub.example"
                ? .redirect(status: 302, location: "https://elsewhere.example/api/stats")
                : .response(status: 200, chunks: [Data("followed".utf8)])
        }
        let raw = try await client().get("https://hub.example/api/stats", secret: secret)
        #expect(raw.status == 302)
        #expect(StubServer.shared.requests.map(\.url.host) == ["hub.example"])
    }

    /// Control for the test above: without the client's delegate, URLSession follows the
    /// stub's redirect, so the stub really exercises the redirect path.
    @Test func stubRedirectIsFollowedByAPlainSession() async throws {
        StubServer.shared.reset { request in
            request.url?.host == "hub.example"
                ? .redirect(status: 302, location: "https://elsewhere.example/api/stats")
                : .response(status: 200, chunks: [Data("followed".utf8)])
        }
        let session = URLSession(configuration: StubServer.configuration())
        defer { session.invalidateAndCancel() }
        let (data, _) = try await session.data(from: URL(string: "https://hub.example/api/stats")!)
        #expect(String(decoding: data, as: UTF8.self) == "followed")
        #expect(StubServer.shared.requests.map(\.url.host) == ["hub.example", "elsewhere.example"])
    }

    // MARK: Plain http to the local network

    @Test func httpWithCredentialGoesToThePrivateAddressLiteral() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let resolver = FakeResolver(["nas.lan": ["8.8.8.8", "2001:db8::1", "192.168.1.4", "10.0.0.2"]])
        let hub = client(resolver)
        _ = try await hub.get("http://nas.lan:17321/base/api/stats?days=7", secret: secret)
        #expect(resolver.queries == ["nas.lan"])
        let request = try #require(StubServer.shared.requests.first)
        #expect(request.url.absoluteString == "http://192.168.1.4:17321/base/api/stats?days=7")
        #expect(request.header("Authorization") == "Bearer \(secret)")
        // That request went out on the session without proxies.
        #expect(hub.directSession.configuration.connectionProxyDictionary?.isEmpty == true)
        #expect(hub.session.configuration.connectionProxyDictionary == nil)
    }

    @Test func httpWithCredentialUsesABracketedIPv6Literal() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let resolver = FakeResolver(["nas.local": ["2606:4700::1111", "fd12:3456::5"]])
        _ = try await client(resolver).get("http://nas.local:17321/api/link", secret: secret)
        let request = try #require(StubServer.shared.requests.first)
        #expect(request.url.absoluteString == "http://[fd12:3456::5]:17321/api/link")
    }

    @Test func httpWithOnlyPublicAddressesIsRefused() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let resolver = FakeResolver(["nas.lan": ["8.8.8.8", "2001:db8::1", "::ffff:192.168.1.4"]])
        let error = await thrownError { _ = try await client(resolver).get("http://nas.lan:17321/api/stats", secret: secret) }
        #expect(error as? HubClientError == .credentialRefused(redactedURL: "http://nas.lan:17321/..."))
        if let error { expectSafe(error) }
        #expect(StubServer.shared.requests.isEmpty)
    }

    @Test func httpResolutionFailureIsATransportErrorWithARedactedURL() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let error = await thrownError { _ = try await client().get("http://nas.lan/api/stats", secret: secret) }
        #expect(error as? HubClientError == .transport(code: .cannotFindHost, redactedURL: "http://nas.lan/..."))
        #expect(StubServer.shared.requests.isEmpty)
    }

    // MARK: Stalled resolution

    private static let shortLimits = HubClient.Limits(
        standard: .init(connect: 0.2, read: 20),
        quick: .init(connect: 0.2, read: 8),
        streamConnect: 0.2
    )

    private func stalledClient(_ limits: HubClient.Limits = shortLimits) -> HubClient {
        HubClient(configuration: StubServer.configuration(), resolver: StalledResolver(), limits: limits)
    }

    @Test func stalledResolutionTimesOutAtTheConnectTimeout() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let start = Date()
        let error = await thrownError { _ = try await stalledClient().getQuick("http://nas.lan/api/stats", secret: secret) }
        #expect(error as? HubClientError == .transport(code: .timedOut, redactedURL: "http://nas.lan/..."))
        #expect(Date().timeIntervalSince(start) < 2)
        #expect(StubServer.shared.requests.isEmpty)
    }

    @Test func cancellingDuringStalledResolutionReturnsAtOnce() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let hub = stalledClient(HubClient.Limits(standard: .init(connect: 30, read: 20), quick: .init(connect: 30, read: 8), streamConnect: 30))
        let start = Date()
        let call = Task { try await hub.get("http://nas.lan/api/stats", secret: secret) }
        try await Task.sleep(nanoseconds: 100_000_000)
        call.cancel()
        let error = await thrownError { _ = try await call.value }
        #expect(error is CancellationError)
        #expect(Date().timeIntervalSince(start) < 2)
    }

    @Test func streamHeaderDeadlineCoversStalledResolution() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let start = Date()
        let error = await thrownError {
            _ = try await collect(stalledClient().stream("http://nas.lan/api/stats/stream", secret: secret))
        }
        #expect(error as? HubClientError == .transport(code: .timedOut, redactedURL: "http://nas.lan/..."))
        #expect(Date().timeIntervalSince(start) < 2)
    }

    /// https skips our own resolution, so only the header watchdog can end this stream.
    @Test func streamFailsWhenHeadersNeverArrive() async throws {
        StubServer.shared.reset { _ in .hang }
        let start = Date()
        let error = await thrownError {
            _ = try await collect(stalledClient().stream("https://hub.example/api/stats/stream", secret: secret))
        }
        #expect(error as? HubClientError == .transport(code: .timedOut, redactedURL: "https://hub.example/..."))
        #expect(Date().timeIntervalSince(start) < 2)
        #expect(StubServer.shared.requests.count == 1)
        if let error { expectSafe(error, sourceSnippets: ["api/"]) }
    }

    @Test func cancelStreamDuringStalledResolutionFinishesCleanly() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let hub = stalledClient(HubClient.Limits(standard: .init(connect: 30, read: 20), quick: .init(connect: 30, read: 8), streamConnect: 30))
        let start = Date()
        let consumer = Task { try await collect(hub.stream("http://nas.lan/api/stats/stream", secret: secret)) }
        try await Task.sleep(nanoseconds: 100_000_000)
        hub.cancelStream()
        #expect(try await consumer.value.isEmpty)
        #expect(Date().timeIntervalSince(start) < 2)
        #expect(StubServer.shared.requests.isEmpty)
    }

    @Test func transportErrorsCarryOnlyARedactedURL() async throws {
        StubServer.shared.reset { _ in .failure(.cannotConnectToHost) }
        let url = "https://hub.example:8443/private-prefix/api/stats?q=hidden"
        let error = await thrownError { _ = try await client().get(url, secret: secret) }
        #expect(error as? HubClientError == .transport(code: .cannotConnectToHost, redactedURL: "https://hub.example:8443/..."))
        if let error { expectSafe(error, sourceSnippets: ["private-prefix", "hidden"]) }
    }

    // MARK: Event stream

    private func collect(_ stream: AsyncThrowingStream<HubOutcome, any Error>) async throws -> [HubOutcome] {
        var outcomes: [HubOutcome] = []
        for try await outcome in stream { outcomes.append(outcome) }
        return outcomes
    }

    @Test func streamAssemblesEventsSplitAcrossChunks() async throws {
        let text = ": heartbeat\n\n" + freshnessEvent("t1") + "event: ignored\ndata: {}\n\n" + freshnessEvent("t€2")
        let bytes = Array(text.utf8)
        // Cut everywhere awkward: inside "event", inside the multi-byte "€", between CR/LF.
        let euro = bytes.firstIndex(of: 0xE2)!
        let cuts = [3, 20, euro + 1, euro + 2, bytes.count - 1]
        var chunks: [Data] = []
        var start = 0
        for cut in cuts {
            chunks.append(Data(bytes[start..<cut]))
            start = cut
        }
        chunks.append(Data(bytes[start...]))
        let pieces = chunks
        StubServer.shared.reset { _ in .response(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: pieces) }

        let outcomes = try await collect(client().stream("https://hub.example/api/stats/stream", secret: secret))
        #expect(outcomes == [
            .freshness(FreshnessUpdate(updatedAt: "t1", staleAfterMs: nil, limitsUpdatedAt: nil, devices: [])),
            .freshness(FreshnessUpdate(updatedAt: "t€2", staleAfterMs: nil, limitsUpdatedAt: nil, devices: [])),
        ])
        let request = try #require(StubServer.shared.requests.first)
        #expect(request.header("Accept") == "text/event-stream")
        #expect(request.header("Authorization") == "Bearer \(secret)")
        #expect(request.header("x-token-monitor-stream") == "2")
        #expect(request.header("Cache-Control") == "no-cache")
    }

    @Test func streamHandlesCRLFAndAnUnterminatedLastLine() async throws {
        let text = "event: freshness\r\ndata: {\"stats\":{\"updatedAt\":\"a\"}}\r\n\r"
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(text.utf8)]) }
        let outcomes = try await collect(client().stream("https://hub.example/api/stats/stream", secret: secret))
        #expect(outcomes == [.freshness(FreshnessUpdate(updatedAt: "a", staleAfterMs: nil, limitsUpdatedAt: nil, devices: []))])
    }

    @Test func streamNonSuccessYieldsOneClassifiedOutcome() async throws {
        StubServer.shared.reset { _ in .response(status: 401, chunks: [Data("{}".utf8)]) }
        let outcomes = try await collect(client().stream("https://hub.example/api/stats/stream", secret: secret))
        #expect(outcomes == [.failure(.unauthorized)])
    }

    @Test func streamRedirectIsNotFollowed() async throws {
        StubServer.shared.reset { request in
            request.url?.host == "hub.example"
                ? .redirect(status: 302, location: "https://elsewhere.example/api/stats/stream")
                : .response(status: 200, headers: sseHeaders, chunks: [Data(freshnessEvent("followed").utf8)])
        }
        let outcomes = try await collect(client().stream("https://hub.example/api/stats/stream", secret: secret))
        #expect(outcomes == [HubResponses.classifyStatsResponse(status: 302, body: "")])
        #expect(StubServer.shared.requests.map(\.url.host) == ["hub.example"])
    }

    @Test func streamRefusedForAPublicHttpHost() async throws {
        StubServer.shared.reset { _ in .response(status: 200) }
        let error = await thrownError {
            _ = try await collect(client().stream("http://hub.example.com/api/stats/stream", secret: secret))
        }
        #expect(error as? HubClientError == .credentialRefused(redactedURL: "http://hub.example.com/..."))
        #expect(StubServer.shared.requests.isEmpty)
    }

    @Test func streamOverHttpGoesToThePrivateAddressLiteral() async throws {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(freshnessEvent("x").utf8)]) }
        let resolver = FakeResolver(["nas": ["203.0.113.9", "192.168.50.2"]])
        let outcomes = try await collect(client(resolver).stream("http://nas:17321/api/stats/stream", secret: secret))
        #expect(outcomes.count == 1)
        #expect(StubServer.shared.requests.first?.url.absoluteString == "http://192.168.50.2:17321/api/stats/stream")
    }

    @Test func cancelStreamEndsTheStreamWithoutAnError() async throws {
        StubServer.shared.reset { _ in .response(status: 200, headers: sseHeaders, chunks: [Data(freshnessEvent("first").utf8)], finish: false) }
        let hub = client()
        var outcomes: [HubOutcome] = []
        for try await outcome in hub.stream("https://hub.example/api/stats/stream", secret: secret) {
            outcomes.append(outcome)
            hub.cancelStream()
        }
        #expect(outcomes.count == 1)
    }

    @Test func consumerCancellationStopsTheRequest() async throws {
        StubServer.shared.reset { _ in .response(status: 200, headers: sseHeaders, chunks: [Data(freshnessEvent("first").utf8)], finish: false) }
        let hub = client()
        let consumer = Task {
            var count = 0
            for try await _ in hub.stream("https://hub.example/api/stats/stream", secret: secret) { count += 1 }
            return count
        }
        while StubServer.shared.requests.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        try await Task.sleep(nanoseconds: 50_000_000)
        consumer.cancel()
        #expect(try await consumer.value == 1)
        for _ in 0..<100 where StubServer.shared.stopCount == 0 { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(StubServer.shared.stopCount == 1)
    }
}
