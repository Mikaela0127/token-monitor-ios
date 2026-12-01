import Foundation
import Observation

/// The app's data layer and screen model in one. Port of Android's `HubRepository`,
/// `HubLink` and `RemoteViewModel`.
///
/// Main-actor isolated: every state change happens on the main actor, so Android's
/// mutexes become plain sequencing. Network calls suspend off the main actor inside
/// `HubClient`; after each `await` the code re-checks `hubEpoch`, so a result that
/// arrives after a hub switch (connect, pair, unpair) is dropped instead of overwriting
/// the new hub's state. Every switch also stops the stream and the history load.
///
/// Credentials: the shared secret and the device token are read from `SecureStore` when a
/// request is made and are never stored in `state`, logged or put into an error.
/// `HubClient` enforces `CredentialPolicy` on every request; this type only chooses
/// which credential belongs to which base URL, and every follow-up request (history,
/// link refresh, stream) reuses the exact `HubConfig` (URL and credential) that produced
/// the result, never a credential looked up again for a URL:
/// - manual mode: the secret saved for exactly that URL (`SecureStore.readBound`); a
///   blank typed secret reuses it only for the same URL; a manual connect ends a link;
/// - linked mode: the device token, sent only to the bound hub's candidate URLs;
/// - pairing: `POST /api/pair` only to local hosts, through `HubClient.postJsonLocal`.
///
/// Trust note, as on Android: in linked mode an mDNS record that names the bound hub id is
/// one of the candidates, so the LAN is trusted not to impersonate the hub (TXT records
/// are unauthenticated). The token only ever goes to local-network addresses.
@MainActor
@Observable
public final class HubRepository: RemoteModeling {
    public private(set) var state = RemoteState()

    @ObservationIgnored private let client: HubClient
    @ObservationIgnored private let secrets: any SecureStore
    @ObservationIgnored private let persistence: any RemotePersistence
    @ObservationIgnored private let discovery: any HubDiscovery
    @ObservationIgnored private let clock: @MainActor () -> Date

    @ObservationIgnored private var foreground = false
    @ObservationIgnored private var pairingWindow = false
    /// Bumped on every hub switch; work started before a switch drops its result.
    @ObservationIgnored private var hubEpoch = 0
    /// One hub change at a time (connect, pair, unpair).
    @ObservationIgnored private var changeInFlight = false
    @ObservationIgnored private var refreshCount = 0
    @ObservationIgnored private var failureCount = 0
    @ObservationIgnored private var lastGoodUrl: String?
    @ObservationIgnored private var lastLinkRefreshAt: Date?
    @ObservationIgnored private var persistedStamp: SurfaceStamp?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var streamGeneration = 0
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var historyGeneration = 0
    @ObservationIgnored private var loadedHistoryRevision: String?
    @ObservationIgnored private var inflightHistoryRevision: String?
    @ObservationIgnored private var startupTask: Task<Void, Never>?
    @ObservationIgnored private var linkTask: Task<Void, Never>?

    static let backgroundDiscoverySeconds: TimeInterval = 4
    static let retryAfterStreamSeconds: TimeInterval = 1
    static let linkRefreshInterval: TimeInterval = 60

    public init(
        client: HubClient,
        secrets: any SecureStore,
        persistence: any RemotePersistence,
        discovery: any HubDiscovery,
        clock: @escaping @MainActor () -> Date = Date.init
    ) {
        self.client = client
        self.secrets = secrets
        self.persistence = persistence
        self.discovery = discovery
        self.clock = clock
        discovery.onHubDiscovered = { [weak self] hub in
            // Bonjour records are unauthenticated: a healthy stream is left alone, so a
            // record naming the bound hub cannot pull the device token away from it.
            guard let self, hub.hubId == self.state.linkBinding?.hubId, self.state.failure != nil else { return }
            self.restartStream()
        }
        discovery.onUpdate = { [weak self] in self?.syncDiscovery() }
        load()
    }

    // MARK: - Load

    private func load() {
        // The secret store holds URL and secret as one item and is the source of truth;
        // the preference only mirrors the URL for display.
        let bound = secrets.readBound()
        let url = bound?.url ?? persistence.hubUrl
        if url != persistence.hubUrl { persistence.hubUrl = url }
        state.hubUrl = url
        let cached = persistence.readSnapshot()
        state.snapshot = cached
        persistedStamp = cached?.surfaceStamp()
        state.islandEnabled = persistence.islandEnabled
        state.limitLayout = persistence.loadLimitLayout()
        failureCount = persistence.failureCount
        state.linkBinding = persistence.readBinding()
        lastGoodUrl = persistence.readLastGoodUrl()
        _ = persistence.ensureDeviceId()
        updateConfigured()
        state.ready = true
        updateDiscovery()
        if !currentConfigs().isEmpty { startupTask = Task { await refreshNow() } }
    }

    private func updateConfigured() {
        state.configured = !state.hubUrl.isEmpty || state.linkBinding != nil
    }

    // MARK: - Configs

    /// One base URL and the credential that may go there.
    struct HubConfig: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        var baseUrl: String
        var credential: String
        /// True for the device token of a linked hub, false for a manual secret.
        var linked: Bool

        // Never print or reflect the credential.
        var description: String { "HubConfig(baseUrl: \(baseUrl), credential: <redacted>, linked: \(linked))" }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: ["baseUrl": baseUrl, "linked": linked]) }
    }

    private func manualConfig() -> HubConfig? {
        guard let bound = secrets.readBound(), !bound.url.isEmpty, !bound.secret.isEmpty else { return nil }
        return HubConfig(baseUrl: bound.url, credential: bound.secret, linked: false)
    }

    /// Linked mode: the bound hub's URLs in contract order, all with the device token.
    private func linkConfigs() -> [HubConfig] {
        guard let binding = state.linkBinding, let token = secrets.readDeviceToken(), !token.isEmpty else { return [] }
        var urls = orderedBaseUrls(discovered: discovery.hubFor(binding.hubId), lastGoodUrl: lastGoodUrl, candidates: binding.candidates)
        // The address that last answered goes first, ahead of the (unauthenticated) Bonjour
        // record, which is only tried when it fails.
        if let lastGood = lastGoodUrl.flatMap(normalizeHubUrl), urls.first != lastGood {
            urls.removeAll { $0 == lastGood }
            urls.insert(lastGood, at: 0)
        }
        return urls.map { HubConfig(baseUrl: $0, credential: token, linked: true) }
    }

    private func currentConfigs() -> [HubConfig] {
        state.linkBinding != nil ? linkConfigs() : (manualConfig().map { [$0] } ?? [])
    }

    // MARK: - Foreground and discovery

    public func onForeground(_ active: Bool) {
        foreground = active
        updateDiscovery()
        if active {
            startStream()
        } else {
            stopStream()
            publishCurrent()
        }
    }

    private func shouldDiscover() -> Bool { foreground && (pairingWindow || state.linkBinding != nil) }

    private func updateDiscovery() {
        if shouldDiscover() { discovery.start() } else { discovery.stop() }
        syncDiscovery()
    }

    private func syncDiscovery() {
        state.nearby = discovery.hubs
        state.discovering = discovery.running
        if let selected = state.selectedHubId, state.nearby.contains(where: { $0.hubId == selected }) { return }
        state.selectedHubId = state.nearby.first?.hubId
    }

    public func startPairing() {
        pairingWindow = true
        updateDiscovery()
    }

    public func stopPairing() {
        pairingWindow = false
        updateDiscovery()
    }

    public func selectHub(_ hubId: String) {
        syncDiscovery()
        if state.nearby.contains(where: { $0.hubId == hubId }) { state.selectedHubId = hubId }
    }

    // MARK: - Hub changes

    typealias FollowUp = @MainActor () async -> Void

    /// Runs one hub change at a time. Returns false (and runs nothing) while another one
    /// is in flight, so the caller can leave its busy flag alone. The follow-up `body`
    /// returns (the first refresh of the new hub) runs after the change is released, so a
    /// slow refresh does not swallow the next change the user asks for.
    @discardableResult
    private func hubChange(_ body: @escaping @MainActor () async -> FollowUp?) -> Bool {
        guard !changeInFlight else { return false }
        changeInFlight = true
        Task {
            let followUp = await body()
            self.changeInFlight = false
            await followUp?()
        }
        return true
    }

    /// The first refresh after a switch; it stops if another switch happens meanwhile.
    private func refreshAfterSwitch() -> FollowUp {
        let epoch = hubEpoch
        return { [weak self] in
            guard let self, epoch == self.hubEpoch else { return }
            await self.refreshNow()
            guard epoch == self.hubEpoch else { return }
            self.startStream()
        }
    }

    /// Ends the current hub's work before a switch: no stream, history load or link
    /// refresh started for it can deliver into the next hub's state.
    private func beginSwitch() {
        hubEpoch += 1
        stopStream()
        historyTask?.cancel()
        historyTask = nil
        historyGeneration += 1
        inflightHistoryRevision = nil
        linkTask?.cancel()
        linkTask = nil
    }

    public func connect(url rawUrl: String, secret: String) {
        let started = hubChange { [weak self] in
            guard let self else { return nil }
            let result = await self.connectNow(rawUrl, secret)
            self.state.busy = false
            self.state.connectResult = result
            return nil
        }
        if started { state.busy = true }
    }

    func connectNow(_ rawUrl: String, _ typedSecret: String) async -> ConnectResult {
        guard let url = normalizeHubUrl(rawUrl) else { return .invalidUrl }
        // The same parse and checks HubClient applies to the request it will send.
        do {
            _ = try RequestGate.check(method: "GET", url: url + "/api/stats", credential: true)
        } catch HubClientError.credentialRefused {
            return .insecureUrl
        } catch {
            return .invalidUrl
        }
        // A blank secret keeps the saved one only for the hub it was saved for, so a saved
        // secret never goes to another address.
        let trimmed = typedSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let secret = trimmed.isEmpty ? secrets.readFor(url: url) : trimmed, !secret.isEmpty else {
            return .missingSecret
        }
        let health: HubClient.Raw
        do {
            health = try await client.get(url + "/api/health", secret: nil)
        } catch {
            return .rejected(.unreachable)
        }
        if let failure = HubResponses.classifyHealth(status: health.status, body: health.body) { return .rejected(failure) }
        let stats: HubClient.Raw
        do {
            stats = try await client.get(url + "/api/stats", secret: secret)
        } catch HubClientError.credentialRefused {
            return .insecureUrl
        } catch HubClientError.invalidCredential {
            return .missingSecret
        } catch {
            return .rejected(.unreachable)
        }
        let outcome = HubResponses.classifyStatsResponse(status: stats.status, body: stats.body)
        if case .failure(let failure) = outcome { return .rejected(failure) }
        guard secrets.write(secret: secret, url: url) else { return .storeFailed }
        beginSwitch()
        // A manual hub replaces a link: the device token must never meet the manual URL.
        let wasLinked = state.linkBinding != nil
        if wasLinked {
            dropLink()
            updateDiscovery()
        }
        // A newly typed secret may belong to a different hub at the same address.
        if wasLinked || url != state.hubUrl || !trimmed.isEmpty { clearCachedSnapshot() }
        state.hubUrl = url
        persistence.hubUrl = url
        updateConfigured()
        apply(outcome, from: HubConfig(baseUrl: url, credential: secret, linked: false), forceHistory: true, epoch: hubEpoch)
        startStream()
        return .connected
    }

    public func pairWithCode(_ code: String) {
        let hub = state.nearby.first { $0.hubId == state.selectedHubId }
        runPairing { [weak self] in
            guard let self else { return .invalidLink }
            let trimmed = code.trimmingCharacters(in: .whitespaces)
            guard let hub, isPairingCode(trimmed) else { return .invalidLink }
            return await self.pairAt(orderedBaseUrls(discovered: hub, lastGoodUrl: nil, candidates: []), expectedHubId: hub.hubId, code: trimmed)
        }
    }

    public func pairWithLink(_ raw: String) {
        runPairing { [weak self] in
            guard let self, let link = parsePairLink(raw), isPairingCode(link.code) else { return .invalidLink }
            let target = DiscoveredHub(
                hubId: link.hubId, hubName: link.hubName, host: link.host, port: link.port,
                addresses: link.candidates, lastSeenAt: Int(self.clock().timeIntervalSince1970 * 1000)
            )
            return await self.pairAt(orderedBaseUrls(discovered: target, lastGoodUrl: nil, candidates: []), expectedHubId: link.hubId, code: link.code)
        }
    }

    private func runPairing(_ attempt: @escaping @MainActor () async -> LinkPairResult) {
        let started = hubChange { [weak self] in
            guard let self else { return nil }
            let result = await attempt()
            self.state.pairingBusy = false
            self.state.pairingResult = result
            return result == .paired ? self.refreshAfterSwitch() : nil
        }
        if started { state.pairingBusy = true }
    }

    /// Posts the pairing code to each URL in turn, on the local network only. Stops at the
    /// first answer from a hub: retrying a rejected code at the hub's other addresses
    /// would spend more of its attempts (stricter than Android, which tries them all).
    /// Only transport errors and unusable responses move on to the next URL.
    func pairAt(_ urls: [String], expectedHubId: String, code: String) async -> LinkPairResult {
        guard !urls.isEmpty, !expectedHubId.isEmpty else { return .invalidLink }
        let body = pairRequestBody(code: code, deviceId: persistence.ensureDeviceId(), deviceName: persistence.deviceName())
        var lastFailure: LinkPairResult = .unreachable
        for baseUrl in urls {
            let raw: HubClient.Raw
            do {
                raw = try await client.postJsonLocal(baseUrl + "/api/pair", body: body)
            } catch {
                continue
            }
            switch classifyPairResponse(status: raw.status, body: raw.body) {
            case .paired(let token, let hub):
                guard hub.id == expectedHubId else { return .hubMismatch }
                return storePair(token: token, hub: hub, baseUrl: baseUrl, expectedHubId: expectedHubId)
            case .invalidCode(let remaining): return .invalidCode(attemptsRemaining: remaining)
            case .locked: return .locked
            case .inactive: return .inactive
            case .expired: return .expired
            case .badRequest: return .badRequest
            case .unreachable: lastFailure = .unreachable
            case .malformed: lastFailure = .malformed
            }
        }
        return lastFailure
    }

    private func storePair(token: String, hub: HubIdentity, baseUrl: String, expectedHubId: String) -> LinkPairResult {
        let binding = HubLinkBinding(
            hubId: hub.id.isEmpty ? expectedHubId : hub.id,
            hubName: hub.name.isEmpty ? "Token Monitor" : hub.name,
            port: hub.port,
            candidates: candidatesForAddresses(hub.addresses, port: hub.port),
            pairedAt: ISO8601DateFormatter().string(from: clock())
        )
        // Token first: a failed binding write leaves a harmless orphan token, while the
        // reverse order would expose a "linked" binding that can never authenticate.
        guard secrets.writeDeviceToken(token) else { return .storeFailed }
        beginSwitch()
        // Drop the previous destination's snapshot so the home page does not show it while
        // the first frame from the new hub is in flight.
        clearCachedSnapshot()
        lastLinkRefreshAt = nil
        persistence.writeBinding(binding)
        let normalized = normalizeHubUrl(baseUrl)
        if let normalized { persistence.writeLastGoodUrl(normalized) } else { persistence.clearLastGoodUrl() }
        lastGoodUrl = normalized
        state.linkBinding = binding
        updateConfigured()
        updateDiscovery()
        return .paired
    }

    public func forgetLink() {
        hubChange { [weak self] in self?.forgetLinkSwitch() }
    }

    func forgetLinkNow() async {
        await forgetLinkSwitch()?()
    }

    /// Drops the link; returns the refresh of the manual hub, if one is saved.
    private func forgetLinkSwitch() -> FollowUp? {
        beginSwitch()
        dropLink()
        clearCachedSnapshot()
        updateConfigured()
        updateDiscovery()
        return manualConfig() != nil ? refreshAfterSwitch() : nil
    }

    /// Removes the binding and the device token.
    private func dropLink() {
        persistence.clearBinding()
        secrets.clearDeviceToken()
        persistence.clearLastGoodUrl()
        lastGoodUrl = nil
        lastLinkRefreshAt = nil
        state.linkBinding = nil
    }

    private func clearCachedSnapshot() {
        state.snapshot = nil
        persistence.writeSnapshot(nil)
        persistedStamp = nil
        state.failure = nil
        setFailureCount(0)
        loadedHistoryRevision = nil
        inflightHistoryRevision = nil
    }

    // MARK: - Refresh

    public func refresh() {
        Task { await refreshNow() }
    }

    /// One read of `/api/stats`, trying each candidate URL in order. Returns the failure,
    /// or nil on success or when the hub changed meanwhile.
    @discardableResult
    public func refreshNow() async -> HubFailure? {
        let epoch = hubEpoch
        if state.linkBinding != nil && !foreground {
            _ = await discovery.discoverOnce(seconds: Self.backgroundDiscoverySeconds)
            guard epoch == hubEpoch else { return nil }
        }
        let configs = currentConfigs()
        guard !configs.isEmpty else {
            if state.linkBinding != nil {
                apply(.failure(.unreachable), from: nil, epoch: epoch)
                return .unreachable
            }
            return nil
        }
        refreshCount += 1
        state.refreshing = true
        defer {
            refreshCount -= 1
            state.refreshing = refreshCount > 0
        }
        var refused = 0
        for config in configs {
            // A switch meanwhile ends the loop: no further candidate gets this credential.
            guard epoch == hubEpoch else { return nil }
            let raw: HubClient.Raw
            do {
                let url = config.baseUrl + "/api/stats"
                raw = config.linked ? try await client.getQuick(url, secret: config.credential)
                    : try await client.get(url, secret: config.credential)
            } catch HubClientError.credentialRefused {
                refused += 1
                continue
            } catch {
                continue
            }
            guard epoch == hubEpoch else { return nil }
            let outcome = HubResponses.classifyStatsResponse(status: raw.status, body: raw.body)
            apply(outcome, from: config, forceHistory: true, epoch: epoch)
            if case .failure(let failure) = outcome { return failure }
            return nil
        }
        guard epoch == hubEpoch else { return nil }
        let failure: HubFailure = refused > 0 && refused == configs.count ? .insecure : .unreachable
        apply(.failure(failure), from: nil, epoch: epoch)
        return failure
    }

    // MARK: - Stream

    private func streamIsCurrent(_ generation: Int, _ epoch: Int) -> Bool {
        !Task.isCancelled && foreground && generation == streamGeneration && epoch == hubEpoch
    }

    private func startStream() {
        guard foreground, streamTask == nil else { return }
        let generation = streamGeneration
        let epoch = hubEpoch
        streamTask = Task { [weak self] in
            defer {
                if let self, generation == self.streamGeneration { self.streamTask = nil }
            }
            var backoff = ReconnectBackoff()
            while let self, self.streamIsCurrent(generation, epoch) {
                let linked = self.state.linkBinding != nil
                let configs = self.currentConfigs()
                if configs.isEmpty && !linked { return }
                if configs.isEmpty { self.apply(.failure(.unreachable), from: nil, epoch: epoch) }
                var success = false
                var refused = 0
                for config in configs {
                    guard self.streamIsCurrent(generation, epoch) else { return }
                    do {
                        for try await outcome in self.client.stream(config.baseUrl + "/api/stats/stream", secret: config.credential) {
                            guard self.streamIsCurrent(generation, epoch) else { return }
                            self.apply(outcome, from: config, epoch: epoch)
                            if case .failure = outcome {} else { success = true }
                        }
                    } catch HubClientError.credentialRefused {
                        refused += 1
                    } catch {
                        // The next candidate, or the next loop, opens the stream again.
                    }
                    if success { break }
                }
                guard self.streamIsCurrent(generation, epoch) else { return }
                if !success && !configs.isEmpty && refused == configs.count {
                    self.apply(.failure(.insecure), from: nil, epoch: epoch)
                }
                let delay: TimeInterval
                if success {
                    backoff.reset()
                    delay = Self.retryAfterStreamSeconds
                } else {
                    delay = TimeInterval(backoff.nextDelayMs()) / 1000
                }
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    private func stopStream() {
        streamGeneration += 1
        client.cancelStream()
        streamTask?.cancel()
        streamTask = nil
    }

    private func restartStream() {
        guard foreground else { return }
        stopStream()
        startStream()
    }

    // MARK: - Applying results

    private func setFailureCount(_ count: Int) {
        guard failureCount != count else { return }
        failureCount = count
        persistence.failureCount = count
    }

    /// Applies one outcome of the current hub. `config` is the URL and credential that
    /// produced it; follow-up requests use exactly that pair.
    private func apply(_ outcome: HubOutcome, from config: HubConfig?, forceHistory: Bool = false, epoch: Int) {
        guard epoch == hubEpoch else { return }
        state.snapshot = reduceSnapshot(state.snapshot, outcome)
        switch outcome {
        case .stats(let snapshot):
            state.failure = nil
            setFailureCount(0)
            publishCurrent()
            if let config {
                if config.linked { noteLinkSuccess(config) }
                refreshHistory(revision: snapshot.historyRevision, force: forceHistory, config: config)
            }
        case .freshness:
            publishCurrent()
        case .failure(let failure):
            state.failure = failure
            setFailureCount(failureCount + 1)
        }
    }

    private func noteLinkSuccess(_ config: HubConfig) {
        guard config.linked, state.linkBinding != nil, let normalized = normalizeHubUrl(config.baseUrl) else { return }
        if normalized != lastGoodUrl {
            lastGoodUrl = normalized
            persistence.writeLastGoodUrl(normalized)
        }
        let now = clock()
        if let last = lastLinkRefreshAt, now.timeIntervalSince(last) < Self.linkRefreshInterval { return }
        lastLinkRefreshAt = now
        let epoch = hubEpoch
        linkTask?.cancel()
        linkTask = Task { [weak self] in await self?.refreshLink(config, epoch: epoch) }
    }

    /// Refreshes name, port and candidates from `GET /api/link`. Failures are ignored.
    private func refreshLink(_ config: HubConfig, epoch: Int) async {
        guard config.linked, let current = state.linkBinding else { return }
        guard let raw = try? await client.getQuick(config.baseUrl + "/api/link", secret: config.credential),
              !Task.isCancelled, epoch == hubEpoch, state.linkBinding?.hubId == current.hubId,
              let status = parseLinkStatus(status: raw.status, body: raw.body),
              status.hub.id == current.hubId,
              let latest = state.linkBinding
        else { return }
        let fresh = candidatesForAddresses(status.hub.addresses, port: status.hub.port)
        var updated = latest
        if !status.hub.name.isEmpty { updated.hubName = status.hub.name }
        updated.port = status.hub.port
        updated.candidates = mergeCandidates(fresh: fresh, existing: latest.candidates)
        if updated != latest {
            state.linkBinding = updated
            persistence.writeBinding(updated)
        }
    }

    private func refreshHistory(revision key: String, force: Bool, config: HubConfig) {
        if !force && !key.isEmpty && key == loadedHistoryRevision { return }
        if !force && key.isEmpty && loadedHistoryRevision != nil { return }
        if !force && inflightHistoryRevision == key { return }
        inflightHistoryRevision = key
        historyTask?.cancel()
        historyGeneration += 1
        let generation = historyGeneration
        let epoch = hubEpoch
        historyTask = Task { [weak self] in
            var days: [DayUsage]?
            if let raw = try? await self?.client.get(config.baseUrl + "/api/history", secret: config.credential),
               (200...299).contains(raw.status) {
                days = try? StatsParser.parseHistoryDays(raw.body)
            }
            guard let self, !Task.isCancelled, generation == self.historyGeneration, epoch == self.hubEpoch else { return }
            if self.inflightHistoryRevision == key { self.inflightHistoryRevision = nil }
            // Only a load that arrived counts as loaded; a failed one is retried on the next
            // stats frame.
            guard let days, var current = self.state.snapshot else { return }
            if !key.isEmpty && current.historyRevision != key { return }
            current.historyDaily = days.overlayLiveToday(current.daily)
            self.state.snapshot = current
            self.loadedHistoryRevision = key.isEmpty ? "loaded" : key
            self.publishCurrent()
        }
    }

    /// Saves the snapshot when what the surfaces show changed; saving reloads the widgets.
    private func publishCurrent() {
        guard let snapshot = state.snapshot else { return }
        let stamp = snapshot.surfaceStamp()
        if stamp != persistedStamp {
            persistence.writeSnapshot(snapshot)
            persistedStamp = stamp
        }
    }

    /// Waits for the launch refresh, the history load and the link refresh (tests use it
    /// to keep the requests of one test out of the next).
    func settle() async {
        await startupTask?.value
        await historyTask?.value
        await linkTask?.value
    }

    // MARK: - Display and layout

    public func setIsland(_ enabled: Bool) {
        // Xiaomi focus notifications have no iOS counterpart; the flag is kept for parity.
        persistence.islandEnabled = enabled
        state.islandEnabled = enabled
    }

    private func updateLayout(_ transform: (LimitLayout) -> LimitLayout) {
        let next = transform(state.limitLayout)
        guard next != state.limitLayout else { return }
        state.limitLayout = next
        persistence.saveLimitLayout(next)
    }

    private var providers: [LimitProvider] { state.snapshot?.providers ?? [] }

    public func setProviderVisible(key: String, visible: Bool) { updateLayout { $0.withVisible(key, visible) } }
    public func moveProvider(key: String, delta: Int) {
        let providers = self.providers
        updateLayout { $0.moved(providers.inLayoutOrder($0), key: key, delta: delta) }
    }
    public func setHomeWindow(provider: LimitProvider, window: LimitWindow, visible: Bool) {
        updateLayout { $0.withWindow(provider, window, visible: visible) }
    }
    public func reorderHome(keys: [String]) {
        let providers = self.providers
        updateLayout { $0.reordered(providers.inLayoutOrder($0), keys) }
    }
    public func resetProviderOrder() { updateLayout { $0.withDefaultOrder() } }
    public func displayChanged() { publishCurrent() }
    public func clearPairingResult() { state.pairingResult = nil }
    public func selectPeriod(_ id: PeriodId) { state.period = id }
    public func selectTab(_ tab: RemoteTab) { state.tab = tab }
    public func clearConnectResult() { state.connectResult = nil }
}
