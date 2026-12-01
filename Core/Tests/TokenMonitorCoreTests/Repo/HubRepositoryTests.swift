import Foundation
import Testing
@testable import TokenMonitorCore

private let secret = "repo-test-secret-1"
private let token = "tmk_repoTestToken123"
private let hubId = "0123456789abcdef"
private let statsBody = #"{"updatedAt":"2026-05-18T00:00:00.000Z","periods":{"today":{"totalTokens":5}}}"#
private let healthBody = #"{"ok":true}"#

@MainActor
final class FakeDiscovery: HubDiscovery {
    var hubs: [DiscoveredHub] = []
    var running = false
    var onHubDiscovered: ((DiscoveredHub) -> Void)?
    var onUpdate: (() -> Void)?
    func start() { running = true; onUpdate?() }
    func stop() { running = false; onUpdate?() }
    func hubFor(_ hubId: String) -> DiscoveredHub? { hubs.first { $0.hubId == hubId } }
    func discoverOnce(seconds: TimeInterval) async -> [DiscoveredHub] { hubs }
}

@MainActor
private func makeRepository(
    resolver: FakeResolver = FakeResolver([:]),
    secrets: InMemorySecureStore = InMemorySecureStore(),
    persistence: InMemoryPersistence = InMemoryPersistence(),
    discovery: FakeDiscovery = FakeDiscovery()
) -> HubRepository {
    HubRepository(
        client: HubClient(configuration: StubServer.configuration(), resolver: resolver),
        secrets: secrets, persistence: persistence, discovery: discovery
    )
}

private func pairBody(hub: String = hubId) -> String {
    #"{"token":"\#(token)","hub":{"id":"\#(hub)","name":"Desk","port":17321,"addresses":["192.168.1.4"]}}"#
}

/// Shares the global URLProtocol stub with `HubClientTests`, so it runs serialized with them.
extension HubClientTests {
    @MainActor @Test func connectSavesTheSecretBoundToItsUrlAndNeverInState() async throws {
        StubServer.shared.reset { request in
            request.url?.path == "/api/health"
                ? .response(status: 200, chunks: [Data(healthBody.utf8)])
                : .response(status: 200, chunks: [Data(statsBody.utf8)])
        }
        let secrets = InMemorySecureStore()
        let repo = makeRepository(secrets: secrets)
        await repo.settle()
        let result = await repo.connectNow("https://hub.example", secret)
        await repo.settle()
        #expect(result == .connected)
        #expect(secrets.readFor(url: "https://hub.example") == secret)
        #expect(repo.state.hubUrl == "https://hub.example")
        #expect(repo.state.snapshot?.today.totalTokens == 5)
        #expect(!String(describing: repo.state).contains(secret))
        let requests = StubServer.shared.requests
        #expect(requests.first { $0.url.path == "/api/health" }?.header("Authorization") == nil)
        #expect(requests.first { $0.url.path == "/api/stats" }?.header("Authorization") == "Bearer \(secret)")
    }

    @MainActor @Test func blankSecretIsReusedOnlyForTheSameUrl() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(healthBody.utf8)]) }
        let secrets = InMemorySecureStore()
        #expect(secrets.write(secret: secret, url: "https://hub.example"))
        let repo = makeRepository(secrets: secrets)
        await repo.settle()
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(healthBody.utf8)]) }
        let result = await repo.connectNow("https://other.example", "  ")
        #expect(result == .missingSecret)
        #expect(StubServer.shared.requests.allSatisfy { $0.header("Authorization") == nil })
        #expect(!StubServer.shared.requests.contains { $0.url.host == "other.example" && $0.url.path == "/api/stats" })
    }

    @MainActor @Test func plainHttpToAPublicHostIsInsecureBeforeAnyRequest() async {
        StubServer.shared.reset { _ in .response(status: 200) }
        let repo = makeRepository()
        #expect(await repo.connectNow("http://hub.example.com", secret) == .insecureUrl)
        #expect(await repo.connectNow("not a url", secret) == .invalidUrl)
        #expect(StubServer.shared.requests.isEmpty)
    }

    @MainActor @Test func pairingStoresTheTokenAndBindingAndStaysOnTheLan() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(pairBody().utf8)]) }
        let secrets = InMemorySecureStore()
        let persistence = InMemoryPersistence()
        let repo = makeRepository(resolver: FakeResolver(["192.168.1.4": ["192.168.1.4"]]), secrets: secrets, persistence: persistence)
        let result = await repo.pairAt(["http://192.168.1.4:17321"], expectedHubId: hubId, code: "123456")
        #expect(result == .paired)
        #expect(secrets.readDeviceToken() == token)
        #expect(persistence.binding?.hubId == hubId)
        #expect(persistence.lastGoodUrl == "http://192.168.1.4:17321")
        #expect(!String(describing: repo.state).contains(token))
        let request = StubServer.shared.requests.first
        #expect(request?.url.absoluteString == "http://192.168.1.4:17321/api/pair")
        #expect(request?.header("Authorization") == nil)
    }

    @MainActor @Test func pairingNeverPostsToAPublicTarget() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(pairBody().utf8)]) }
        let secrets = InMemorySecureStore()
        let repo = makeRepository(resolver: FakeResolver(["8.8.8.8": ["8.8.8.8"], "evil.example": ["192.168.1.4"]]), secrets: secrets)
        let result = await repo.pairAt(
            ["http://8.8.8.8:17321", "https://evil.example", "http://hub.example.com:17321"],
            expectedHubId: hubId, code: "123456"
        )
        #expect(result == .unreachable)
        #expect(StubServer.shared.requests.isEmpty)
        #expect(secrets.readDeviceToken() == nil)
    }

    @MainActor @Test func pairingWithAnotherHubIsAMismatchAndStoresNothing() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(pairBody(hub: "fedcba9876543210").utf8)]) }
        let secrets = InMemorySecureStore()
        let persistence = InMemoryPersistence()
        let repo = makeRepository(resolver: FakeResolver(["192.168.1.4": ["192.168.1.4"]]), secrets: secrets, persistence: persistence)
        #expect(await repo.pairAt(["http://192.168.1.4:17321"], expectedHubId: hubId, code: "123456") == .hubMismatch)
        #expect(secrets.readDeviceToken() == nil)
        #expect(persistence.binding == nil)
    }

    @MainActor @Test func linkedRefreshSendsTheTokenOnlyToTheBoundHub() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(statsBody.utf8)]) }
        let secrets = InMemorySecureStore()
        _ = secrets.writeDeviceToken(token)
        #expect(secrets.write(secret: secret, url: "https://manual.example"))
        let persistence = InMemoryPersistence()
        persistence.binding = HubLinkBinding(hubId: hubId, hubName: "Desk", port: 17321, candidates: ["192.168.1.4:17321"], pairedAt: "2026-05-18T00:00:00Z")
        let repo = makeRepository(resolver: FakeResolver(["192.168.1.4": ["192.168.1.4"]]), secrets: secrets, persistence: persistence)
        await repo.settle()
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(statsBody.utf8)]) }
        #expect(await repo.refreshNow() == nil)
        await repo.settle()
        let requests = StubServer.shared.requests.filter { $0.url.path == "/api/stats" }
        #expect(!requests.isEmpty)
        #expect(requests.allSatisfy { $0.url.host == "192.168.1.4" && $0.header("Authorization") == "Bearer \(token)" })
    }
}

private func linkedBinding() -> HubLinkBinding {
    HubLinkBinding(hubId: hubId, hubName: "Desk", port: 17321, candidates: ["192.168.1.4:17321"], pairedAt: "2026-05-18T00:00:00Z")
}

extension HubClientTests {
    @MainActor @Test func manualConnectWhileLinkedDropsTheLinkAndNeverSendsTheToken() async {
        StubServer.shared.reset { request in
            request.url?.path == "/api/health"
                ? .response(status: 200, chunks: [Data(healthBody.utf8)])
                : .response(status: 200, chunks: [Data(statsBody.utf8)])
        }
        let secrets = InMemorySecureStore()
        _ = secrets.writeDeviceToken(token)
        let persistence = InMemoryPersistence()
        persistence.binding = linkedBinding()
        let repo = makeRepository(resolver: FakeResolver(["192.168.1.4": ["192.168.1.4"]]), secrets: secrets, persistence: persistence)
        await repo.settle()
        StubServer.shared.reset { request in
            request.url?.path == "/api/health"
                ? .response(status: 200, chunks: [Data(healthBody.utf8)])
                : .response(status: 200, chunks: [Data(statsBody.utf8)])
        }
        #expect(await repo.connectNow("https://manual.example", secret) == .connected)
        await repo.settle()
        let toManual = StubServer.shared.requests.filter { $0.url.host == "manual.example" }
        #expect(!toManual.isEmpty)
        #expect(toManual.allSatisfy { $0.header("Authorization") != "Bearer \(token)" })
        #expect(repo.state.linkBinding == nil)
        #expect(secrets.readDeviceToken() == nil)
        #expect(persistence.binding == nil)
        #expect(persistence.lastGoodUrl == nil)
    }

    @MainActor @Test func blankSecretReusesTheSavedOneForTheSameUrl() async {
        StubServer.shared.reset { request in
            request.url?.path == "/api/health"
                ? .response(status: 200, chunks: [Data(healthBody.utf8)])
                : .response(status: 200, chunks: [Data(statsBody.utf8)])
        }
        let secrets = InMemorySecureStore()
        #expect(secrets.write(secret: secret, url: "https://hub.example"))
        let repo = makeRepository(secrets: secrets)
        await repo.settle()
        #expect(await repo.connectNow("https://hub.example/", "") == .connected)
        await repo.settle()
        #expect(StubServer.shared.requests.contains { $0.url.path == "/api/stats" && $0.header("Authorization") == "Bearer \(secret)" })
    }

    @MainActor @Test func pairingPostsOnlyToResolvedLocalPlainHttp() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(pairBody().utf8)]) }
        let client = HubClient(
            configuration: StubServer.configuration(),
            resolver: FakeResolver(["hub.local": ["8.8.8.8"], "nas.local": ["192.168.1.9"]])
        )
        for url in ["http://hub.local:17321/api/pair", "https://nas.local/api/pair", "http://user@nas.local:17321/api/pair"] {
            await #expect(throws: HubClientError.self) { _ = try await client.postJsonLocal(url, body: "{}") }
        }
        #expect(StubServer.shared.requests.isEmpty)
        _ = try? await client.postJsonLocal("http://nas.local:17321/api/pair", body: "{}")
        #expect(StubServer.shared.requests.map(\.url.absoluteString) == ["http://192.168.1.9:17321/api/pair"])
    }

    @MainActor @Test func pairingStopsAtTheFirstAnswerFromAHub() async {
        StubServer.shared.reset { _ in .response(status: 401, chunks: [Data(#"{"error":"invalid_code","attemptsRemaining":4}"#.utf8)]) }
        let repo = makeRepository(resolver: FakeResolver(["192.168.1.4": ["192.168.1.4"], "10.0.0.4": ["10.0.0.4"]]))
        let result = await repo.pairAt(["http://192.168.1.4:17321", "http://10.0.0.4:17321"], expectedHubId: hubId, code: "123456")
        #expect(result == .invalidCode(attemptsRemaining: 4))
        #expect(StubServer.shared.requests.count == 1)
        #expect(await repo.pairAt(["http://192.168.1.4:17321"], expectedHubId: "", code: "123456") == .invalidLink)
    }

    @MainActor @Test func forgetLinkClearsTheTokenAndTheSnapshot() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(statsBody.utf8)]) }
        let secrets = InMemorySecureStore()
        _ = secrets.writeDeviceToken(token)
        let persistence = InMemoryPersistence()
        persistence.binding = linkedBinding()
        let repo = makeRepository(resolver: FakeResolver(["192.168.1.4": ["192.168.1.4"]]), secrets: secrets, persistence: persistence)
        await repo.settle()
        #expect(repo.state.snapshot != nil)
        await repo.forgetLinkNow()
        #expect(secrets.readDeviceToken() == nil)
        #expect(repo.state.snapshot == nil)
        #expect(persistence.snapshot == nil)
        #expect(!repo.state.configured)
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(statsBody.utf8)]) }
        #expect(await repo.refreshNow() == nil)
        #expect(StubServer.shared.requests.isEmpty)
    }

    @MainActor @Test func aSecondHubChangeWhileOneRunsLeavesItsBusyFlagAlone() async {
        StubServer.shared.reset { _ in .response(status: 503) }
        let repo = makeRepository()
        repo.connect(url: "https://hub.example", secret: secret)
        #expect(repo.state.busy)
        repo.pairWithLink("tokenmonitor://pair?id=\(hubId)&code=123456&host=192.168.1.4&port=17321")
        #expect(!repo.state.pairingBusy)
        // Let the connect finish so its request stays inside this test.
        for _ in 0..<200 where repo.state.busy { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(!repo.state.busy)
        #expect(repo.state.connectResult != nil)
    }
}

@Suite struct BonjourRecordTests {
    @Test func txtRecordWithAddrsBecomesAHub() throws {
        let record = BonjourDiscovery.Record(
            serviceName: "tm-\(hubId)",
            attributes: ["id": hubId, "name": "Desk%20Mac", "addrs": "192.168.1.4:17321,10.0.0.4:17321"]
        )
        let hub = try #require(BonjourDiscovery.hub(from: record, seenAt: Date(timeIntervalSince1970: 1)))
        #expect(hub.hubId == hubId)
        #expect(hub.hubName == "Desk Mac")
        #expect(hub.host == "192.168.1.4")
        #expect(hub.port == 17321)
        #expect(hub.addresses == ["192.168.1.4:17321", "10.0.0.4:17321"])
    }

    @Test func recordsWithoutUsableAddrsOrIdAreSkipped() {
        let noAddrs = BonjourDiscovery.Record(serviceName: "tm-\(hubId)", attributes: ["id": hubId])
        #expect(BonjourDiscovery.hub(from: noAddrs, seenAt: Date()) == nil)
        let publicOnly = BonjourDiscovery.Record(serviceName: "x", attributes: ["addrs": "999.1.1.1:80"])
        #expect(BonjourDiscovery.hub(from: publicOnly, seenAt: Date()) == nil)
        let noId = BonjourDiscovery.Record(serviceName: "printer", attributes: ["addrs": "192.168.1.4:17321"])
        #expect(BonjourDiscovery.hub(from: noId, seenAt: Date()) == nil)
    }
}

extension HubClientTests {
    @MainActor @Test func manualConnectToTheEarlierUrlWhileLinkedStopsDiscoveryAndClearsTheSnapshot() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(#"{"periods":{"today":{"totalTokens":7}}}"#.utf8)]) }
        let secrets = InMemorySecureStore()
        _ = secrets.writeDeviceToken(token)
        let persistence = InMemoryPersistence()
        persistence.binding = linkedBinding()
        persistence.hubUrl = "https://manual.example"
        let discovery = FakeDiscovery()
        let repo = makeRepository(resolver: FakeResolver(["192.168.1.4": ["192.168.1.4"]]), secrets: secrets, persistence: persistence, discovery: discovery)
        await repo.settle()
        repo.onForeground(true)
        #expect(discovery.running)
        #expect(repo.state.snapshot?.today.totalTokens == 7)
        StubServer.shared.reset { request in
            request.url?.path == "/api/health"
                ? .response(status: 200, chunks: [Data(healthBody.utf8)])
                : .response(status: 200, chunks: [Data(statsBody.utf8)])
        }
        #expect(await repo.connectNow("https://manual.example", secret) == .connected)
        #expect(!discovery.running)
        #expect(repo.state.snapshot?.today.totalTokens == 5)
        repo.onForeground(false)
        await repo.settle()
    }
}

@Suite struct FreshInstallTests {
    @Test func aFreshInstallClearsLeftoverSecretsOnce() throws {
        let suite = "fresh-install-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let secrets = InMemorySecureStore()
        #expect(secrets.write(secret: "left-over", url: "https://hub.example"))
        #expect(secrets.writeDeviceToken("tmk_leftOver1"))
        StoredPersistence.clearSecretsOnFreshInstall(secrets, defaults: defaults)
        #expect(secrets.readBound() == nil)
        #expect(secrets.readDeviceToken() == nil)
        // Later launches keep what this install saved.
        #expect(secrets.write(secret: "kept", url: "https://hub.example"))
        #expect(secrets.writeDeviceToken("tmk_kept1"))
        StoredPersistence.clearSecretsOnFreshInstall(secrets, defaults: defaults)
        #expect(secrets.readFor(url: "https://hub.example") == "kept")
        #expect(secrets.readDeviceToken() == "tmk_kept1")
    }
}

extension HubClientTests {
    /// A Bonjour record naming the bound hub is unauthenticated, so the address that last
    /// answered is tried first and the record only when that fails.
    @MainActor @Test func linkedRefreshTriesTheLastGoodUrlBeforeABonjourRecord() async {
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(statsBody.utf8)]) }
        let secrets = InMemorySecureStore()
        _ = secrets.writeDeviceToken(token)
        let persistence = InMemoryPersistence()
        persistence.binding = linkedBinding()
        persistence.lastGoodUrl = "http://192.168.1.4:17321"
        let discovery = FakeDiscovery()
        discovery.hubs = [DiscoveredHub(hubId: hubId, hubName: "Desk", host: "192.168.1.99", port: 8080, addresses: ["192.168.1.99:8080"], lastSeenAt: 0)]
        let resolver = FakeResolver(["192.168.1.4": ["192.168.1.4"], "192.168.1.99": ["192.168.1.99"]])
        let repo = makeRepository(resolver: resolver, secrets: secrets, persistence: persistence, discovery: discovery)
        await repo.settle()
        StubServer.shared.reset { _ in .response(status: 200, chunks: [Data(statsBody.utf8)]) }
        #expect(await repo.refreshNow() == nil)
        await repo.settle()
        let hosts = StubServer.shared.requests.filter { $0.url.path == "/api/stats" }.map(\.url.host)
        #expect(hosts.first == "192.168.1.4")
        #expect(!hosts.contains("192.168.1.99"))
    }

    @Test func hubConfigNeverPrintsItsCredential() {
        let config = HubRepository.HubConfig(baseUrl: "https://hub.example", credential: secret, linked: false)
        var dumped = ""
        dump(config, to: &dumped)
        for text in [String(describing: config), String(reflecting: config), "\(config)", dumped] {
            #expect(!text.contains(secret))
        }
    }
}
