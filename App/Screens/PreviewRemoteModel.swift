import Foundation
import Observation
import TokenMonitorCore

/// In-memory `RemoteModeling` implementation seeded from `PreviewData` for SwiftUI previews
/// and local simulator runs. Performs no networking or storage and never retains secrets.
@MainActor
@Observable
final class PreviewRemoteModel: RemoteModeling {
    var state: RemoteState

    private var isForeground = false
    private var refreshGeneration = 0

    static let sampleNearby: [DiscoveredHub] = [
        DiscoveredHub(
            hubId: "a1b2c3d4e5f60708",
            hubName: "MacBook Pro",
            host: "192.168.1.42",
            port: 17321,
            addresses: ["192.168.1.42:17321"],
            lastSeenAt: 0
        ),
        DiscoveredHub(
            hubId: "0807f6e5d4c3b2a1",
            hubName: "Mac Studio",
            host: "192.168.1.88",
            port: 17321,
            addresses: ["192.168.1.88:17321"],
            lastSeenAt: 0
        ),
    ]

    static let sampleBinding = HubLinkBinding(
        hubId: "a1b2c3d4e5f60708",
        hubName: "MacBook Pro",
        port: 17321,
        candidates: ["192.168.1.42:17321"],
        pairedAt: "2026-05-18T18:00:00.000Z"
    )

    static func seededState(
        ready: Bool = true,
        configured: Bool = true,
        linked: Bool = false,
        snapshot: StatsSnapshot? = PreviewData.snapshot,
        failure: HubFailure? = nil,
        tab: RemoteTab = .home,
        period: PeriodId = .today,
        discovering: Bool = false,
        nearby: [DiscoveredHub] = [],
        pairingResult: LinkPairResult? = nil,
        connectResult: ConnectResult? = nil,
        limitLayout: LimitLayout = LimitLayout()
    ) -> RemoteState {
        var state = RemoteState()
        state.ready = ready
        state.configured = configured
        state.hubUrl = configured && !linked ? "https://hub.example.com" : ""
        state.snapshot = configured ? snapshot : nil
        state.failure = failure
        state.period = period
        state.tab = tab
        state.linkBinding = linked ? sampleBinding : nil
        state.nearby = nearby
        state.discovering = discovering
        state.selectedHubId = nearby.first?.hubId
        state.pairingResult = pairingResult
        state.connectResult = connectResult
        state.limitLayout = limitLayout
        return state
    }

    init(state: RemoteState = PreviewRemoteModel.seededState()) {
        self.state = state
    }

    static func unconfigured(
        nearby: [DiscoveredHub] = sampleNearby,
        discovering: Bool = true,
        pairingResult: LinkPairResult? = nil,
        connectResult: ConnectResult? = nil
    ) -> PreviewRemoteModel {
        PreviewRemoteModel(
            state: seededState(
                configured: false,
                snapshot: nil,
                discovering: discovering,
                nearby: nearby,
                pairingResult: pairingResult,
                connectResult: connectResult
            )
        )
    }

    static func linked() -> PreviewRemoteModel {
        PreviewRemoteModel(state: seededState(configured: true, linked: true))
    }

    func onForeground(_ active: Bool) {
        isForeground = active
    }

    func connect(url: String, secret: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let normalized = Self.validatedHubUrl(trimmed) else {
            state.connectResult = .invalidUrl
            return
        }
        guard Self.isTransportAllowed(normalized) else {
            state.connectResult = .insecureUrl
            return
        }
        let hasTypedSecret = !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let keepsSavedSecret = !hasTypedSecret && normalized == state.hubUrl && !state.hubUrl.isEmpty
        guard hasTypedSecret || keepsSavedSecret else {
            state.connectResult = .missingSecret
            return
        }

        state.busy = false
        state.hubUrl = normalized
        state.configured = true
        state.failure = nil
        if state.snapshot == nil {
            state.snapshot = PreviewData.snapshot
        }
        state.connectResult = .connected
    }

    func refresh() {
        guard !state.refreshing else { return }
        refreshGeneration &+= 1
        let generation = refreshGeneration
        state.refreshing = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, self.refreshGeneration == generation else { return }
            var current = self.state.snapshot ?? PreviewData.snapshot
            current.today.totalTokens += 4_250
            current.today.costUsd += 0.01
            current.month.totalTokens += 4_250
            current.month.costUsd += 0.01
            current.allTime.totalTokens += 4_250
            current.allTime.costUsd += 0.01
            self.state.snapshot = current
            self.state.failure = nil
            self.state.refreshing = false
        }
    }

    func setIsland(_ enabled: Bool) {
        state.islandEnabled = enabled
    }

    func setProviderVisible(key: String, visible: Bool) {
        state.limitLayout = state.limitLayout.withVisible(key, visible)
    }

    func moveProvider(key: String, delta: Int) {
        let providers = state.snapshot?.providers ?? []
        state.limitLayout = state.limitLayout.moved(
            providers.inLayoutOrder(state.limitLayout),
            key: key,
            delta: delta
        )
    }

    func setHomeWindow(provider: LimitProvider, window: LimitWindow, visible: Bool) {
        state.limitLayout = state.limitLayout.withWindow(provider, window, visible: visible)
    }

    func reorderHome(keys: [String]) {
        let providers = state.snapshot?.providers ?? []
        state.limitLayout = state.limitLayout.reordered(
            providers.inLayoutOrder(state.limitLayout),
            keys
        )
    }

    func resetProviderOrder() {
        state.limitLayout = state.limitLayout.withDefaultOrder()
    }

    func displayChanged() {}

    func startPairing() {
        state.discovering = true
        if state.nearby.isEmpty {
            state.nearby = Self.sampleNearby
        }
        if let selected = state.selectedHubId, state.nearby.contains(where: { $0.hubId == selected }) {
            return
        }
        state.selectedHubId = state.nearby.first?.hubId
    }

    func stopPairing() {
        state.discovering = false
    }

    func selectHub(_ hubId: String) {
        state.selectedHubId = hubId
        state.pairingResult = nil
    }

    func pairWithCode(_ code: String) {
        guard let hubId = state.selectedHubId,
              let hub = state.nearby.first(where: { $0.hubId == hubId })
        else {
            state.pairingResult = .unreachable
            return
        }
        guard isPairingCode(code) else {
            state.pairingResult = .invalidCode(attemptsRemaining: 2)
            return
        }
        let candidates = hub.addresses.isEmpty ? ["\(hub.host):\(hub.port)"] : hub.addresses
        state.linkBinding = HubLinkBinding(
            hubId: hub.hubId,
            hubName: hub.hubName,
            port: hub.port,
            candidates: candidates,
            pairedAt: "2026-05-18T18:05:00.000Z"
        )
        state.configured = true
        state.failure = nil
        if state.snapshot == nil {
            state.snapshot = PreviewData.snapshot
        }
        state.pairingResult = .paired
    }

    func pairWithLink(_ raw: String) {
        guard let link = parsePairLink(raw) else {
            state.pairingResult = .invalidLink
            return
        }
        let candidates = link.candidates.isEmpty ? ["\(link.host):\(link.port)"] : link.candidates
        state.linkBinding = HubLinkBinding(
            hubId: link.hubId,
            hubName: link.hubName,
            port: link.port,
            candidates: candidates,
            pairedAt: "2026-05-18T18:05:00.000Z"
        )
        state.configured = true
        state.failure = nil
        if state.snapshot == nil {
            state.snapshot = PreviewData.snapshot
        }
        state.pairingResult = .paired
    }

    func forgetLink() {
        state.linkBinding = nil
        state.pairingResult = nil
        state.failure = nil
        state.configured = !state.hubUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func clearPairingResult() {
        state.pairingResult = nil
    }

    func selectPeriod(_ id: PeriodId) {
        state.period = id
    }

    func selectTab(_ tab: RemoteTab) {
        state.tab = tab
    }

    func clearConnectResult() {
        state.connectResult = nil
    }

    private static func validatedHubUrl(_ raw: String) -> String? {
        guard !raw.isEmpty,
              let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              components.query == nil,
              components.fragment == nil
        else { return nil }
        var normalized = raw
        while normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    private static func isTransportAllowed(_ url: String) -> Bool {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased()
        else { return false }
        if scheme == "https" { return true }
        if host == "localhost" || host == "::1" || host.hasSuffix(".local") {
            return true
        }
        if host.hasPrefix("127.") || host.hasPrefix("10.") || host.hasPrefix("192.168.") {
            return true
        }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count == 4, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }
}
