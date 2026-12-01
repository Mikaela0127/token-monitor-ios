import Foundation

/// The non-secret state `HubRepository` keeps between launches (Android: DataStore
/// preferences, `SnapshotFile`, `LinkStore`). Secrets are never part of it: the shared
/// secret and the device token live only in `SecureStore`.
@MainActor
public protocol RemotePersistence: AnyObject {
    var hubUrl: String { get set }
    var islandEnabled: Bool { get set }
    var failureCount: Int { get set }
    func loadLimitLayout() -> LimitLayout
    func saveLimitLayout(_ layout: LimitLayout)
    func readSnapshot() -> StatsSnapshot?
    /// nil deletes the cached snapshot.
    func writeSnapshot(_ snapshot: StatsSnapshot?)
    func readBinding() -> HubLinkBinding?
    func writeBinding(_ binding: HubLinkBinding)
    func clearBinding()
    func readLastGoodUrl() -> String?
    func writeLastGoodUrl(_ url: String)
    func clearLastGoodUrl()
    /// A stable per-install id for `POST /api/pair`, created on first use.
    func ensureDeviceId() -> String
    /// The name the hub shows for this phone.
    func deviceName() -> String
}

/// In-memory `RemotePersistence` for tests and previews.
@MainActor
public final class InMemoryPersistence: RemotePersistence {
    public var hubUrl = ""
    public var islandEnabled = false
    public var failureCount = 0
    public var layout = LimitLayout()
    public var snapshot: StatsSnapshot?
    public var binding: HubLinkBinding?
    public var lastGoodUrl: String?
    public var deviceId = ""
    public var name = "iPhone"

    public init() {}

    public func loadLimitLayout() -> LimitLayout { layout }
    public func saveLimitLayout(_ layout: LimitLayout) { self.layout = layout }
    public func readSnapshot() -> StatsSnapshot? { snapshot }
    public func writeSnapshot(_ snapshot: StatsSnapshot?) { self.snapshot = snapshot }
    public func readBinding() -> HubLinkBinding? { binding }
    public func writeBinding(_ binding: HubLinkBinding) { self.binding = binding }
    public func clearBinding() { binding = nil }
    public func readLastGoodUrl() -> String? { lastGoodUrl }
    public func writeLastGoodUrl(_ url: String) { lastGoodUrl = url }
    public func clearLastGoodUrl() { lastGoodUrl = nil }
    public func ensureDeviceId() -> String {
        if deviceId.isEmpty { deviceId = UUID().uuidString.lowercased() }
        return deviceId
    }
    public func deviceName() -> String { name }
}
