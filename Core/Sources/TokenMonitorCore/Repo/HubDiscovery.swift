import Foundation
import Network
import Observation

/// Finds Token Monitor hubs on the LAN (`_tokenmonitor._tcp`). Port of Android's
/// `LanDiscovery`. Main-actor isolated, so the hub list needs no lock.
@MainActor
public protocol HubDiscovery: AnyObject {
    var hubs: [DiscoveredHub] { get }
    var running: Bool { get }
    /// Called for every newly seen or updated hub.
    var onHubDiscovered: ((DiscoveredHub) -> Void)? { get set }
    /// Called after `hubs` or `running` changed.
    var onUpdate: (() -> Void)? { get set }
    func start()
    func stop()
    /// The freshest view of `hubId`, or nil when it was not seen in the last 120 s.
    func hubFor(_ hubId: String) -> DiscoveredHub?
    /// Browses for `seconds` (unless already browsing) and returns what was found.
    func discoverOnce(seconds: TimeInterval) async -> [DiscoveredHub]
}

/// `HubDiscovery` on `NWBrowser` with TXT records.
///
/// Android resolves each service (SRV + A records) through NsdManager. Here the TXT
/// record is enough: the hub publishes `id`, `name` and `addrs` (`ip:port,...`), and
/// `discoveryFromService` falls back to the first `addrs` entry when the host name is
/// not usable. A service without `addrs` is skipped instead of resolved, so the result
/// only ever holds IPv4 candidates the Link parser accepted.
///
/// The app needs `NSLocalNetworkUsageDescription` and `NSBonjourServices` containing
/// `_tokenmonitor._tcp` in its Info.plist, or iOS refuses to browse.
@MainActor
@Observable
public final class BonjourDiscovery: HubDiscovery {
    public static let serviceType = "_tokenmonitor._tcp"
    static let expirySeconds: TimeInterval = 120
    /// At most this many hubs are kept, so a flood of fake services cannot grow the list.
    static let maxHubs = 32

    public private(set) var hubs: [DiscoveredHub] = []
    public private(set) var running = false
    @ObservationIgnored public var onHubDiscovered: ((DiscoveredHub) -> Void)?
    @ObservationIgnored public var onUpdate: (() -> Void)?

    @ObservationIgnored private var browser: NWBrowser?
    /// `start()` asked for browsing (foreground or pairing).
    @ObservationIgnored private var wanted = false
    /// `discoverOnce` calls currently waiting; each keeps the browser alive.
    @ObservationIgnored private var oneShots = 0
    /// Bumped on every start and stop, so callbacks of an older browser are ignored.
    @ObservationIgnored private var generation = 0
    /// Last sighting per hub id, kept after the service disappears until it expires.
    @ObservationIgnored private var seen: [String: DiscoveredHub] = [:]
    @ObservationIgnored private let now: @MainActor () -> Date

    public init(now: @escaping @MainActor () -> Date = Date.init) {
        self.now = now
    }

    public func start() {
        wanted = true
        ensureBrowsing()
    }

    public func stop() {
        wanted = false
        if oneShots == 0 { endBrowsing() }
    }

    private func ensureBrowsing() {
        guard browser == nil else { return }
        generation += 1
        let current = generation
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: parameters)
        // The browser delivers on the main queue (start(queue: .main) below), so the
        // handlers run on the main actor in order, without an extra hop.
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let records = results.compactMap(Self.record(from:))
            MainActor.assumeIsolated { self?.apply(records, generation: current) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: self?.setRunning(true, generation: current)
                // .waiting: blocked, for example when Local Network access is denied.
                case .waiting: self?.setRunning(false, generation: current)
                case .failed, .cancelled: self?.browserEnded(generation: current)
                default: break
                }
            }
        }
        self.browser = browser
        running = true
        browser.start(queue: .main)
        onUpdate?()
    }

    private func endBrowsing() {
        generation += 1
        browser?.browseResultsChangedHandler = nil
        browser?.stateUpdateHandler = nil
        browser?.cancel()
        browser = nil
        running = false
        prune()
        onUpdate?()
    }

    public func hubFor(_ hubId: String) -> DiscoveredHub? {
        guard let hub = seen[hubId], isFresh(hub) else { return nil }
        return hub
    }

    public func discoverOnce(seconds: TimeInterval) async -> [DiscoveredHub] {
        oneShots += 1
        ensureBrowsing()
        if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(min(seconds, 60) * 1_000_000_000)) }
        oneShots -= 1
        // Keeps browsing when start() asked for it meanwhile, or another call still waits.
        if oneShots == 0 && !wanted { endBrowsing() }
        prune()
        return hubs
    }

    // MARK: - Results

    /// One service's raw fields, taken off the browser queue as plain values.
    struct Record: Sendable {
        var serviceName: String
        var attributes: [String: String]
    }

    nonisolated static func record(from result: NWBrowser.Result) -> Record? {
        guard case let .service(name, _, _, _) = result.endpoint else { return nil }
        guard case let .bonjour(txt) = result.metadata else { return Record(serviceName: name, attributes: [:]) }
        var attributes: [String: String] = [:]
        for (key, value) in txt.dictionary { attributes[key.lowercased()] = value }
        return Record(serviceName: name, attributes: attributes)
    }

    /// The port a TXT-only record implies: the port of its first valid `addrs` entry.
    nonisolated static func hub(from record: Record, seenAt: Date) -> DiscoveredHub? {
        guard let first = parseCandidateList(record.attributes["addrs"] ?? "").first,
              let colon = first.lastIndex(of: ":"),
              let port = Int(first[first.index(after: colon)...])
        else { return nil }
        return discoveryFromService(
            serviceName: record.serviceName,
            host: "",
            port: port,
            attributes: record.attributes,
            lastSeenAt: Int(seenAt.timeIntervalSince1970 * 1000)
        )
    }

    func apply(_ records: [Record], generation: Int) {
        guard generation == self.generation else { return }
        let stamp = now()
        for record in records {
            guard let hub = Self.hub(from: record, seenAt: stamp) else { continue }
            let changed = seen[hub.hubId].map { !$0.sameAddress(as: hub) } ?? true
            seen[hub.hubId] = hub
            if changed { onHubDiscovered?(hub) }
        }
        prune()
        onUpdate?()
    }

    private func setRunning(_ value: Bool, generation: Int) {
        guard generation == self.generation, running != value else { return }
        running = value
        onUpdate?()
    }

    private func browserEnded(generation: Int) {
        guard generation == self.generation else { return }
        browser = nil
        running = false
        onUpdate?()
    }

    private func isFresh(_ hub: DiscoveredHub) -> Bool {
        let age = now().timeIntervalSince1970 * 1000 - Double(hub.lastSeenAt)
        return age <= Self.expirySeconds * 1000
    }

    private func prune() {
        seen = seen.filter { isFresh($0.value) }
        if seen.count > Self.maxHubs {
            let newest = seen.values.sorted { $0.lastSeenAt > $1.lastSeenAt }.prefix(Self.maxHubs)
            seen = Dictionary(uniqueKeysWithValues: newest.map { ($0.hubId, $0) })
        }
        hubs = seen.values.sorted { $0.hubName.utf16.lexicographicallyPrecedes($1.hubName.utf16) }
    }
}

private extension DiscoveredHub {
    func sameAddress(as other: DiscoveredHub) -> Bool {
        host == other.host && port == other.port && addresses == other.addresses && hubName == other.hubName
    }
}
