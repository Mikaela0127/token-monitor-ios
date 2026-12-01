import Foundation

/// `RemotePersistence` on the real stores: `RemotePreferences` (UserDefaults),
/// `SnapshotCache` (a file) and `LinkBindingStore`. Holds nothing secret.
@MainActor
public final class StoredPersistence: RemotePersistence {
    private let preferences: RemotePreferences
    private let snapshots: SnapshotCache
    private let link: LinkBindingStore
    private let snapshotWritten: @MainActor () -> Void

    /// `snapshotWritten` runs after every successful snapshot write or delete; the app uses
    /// it to reload the widgets.
    public init(
        preferences: RemotePreferences,
        snapshotDirectory: URL,
        deviceName: String?,
        snapshotWritten: @escaping @MainActor () -> Void = {}
    ) {
        self.preferences = preferences
        self.snapshots = SnapshotCache(directory: snapshotDirectory)
        self.link = LinkBindingStore(preferences: preferences, deviceName: deviceName)
        self.snapshotWritten = snapshotWritten
    }

    /// The app's default stores: standard user defaults, and for the snapshot the App
    /// Group's Caches directory, where the widget extension reads it (it is regenerated
    /// from the hub, so it stays out of backups). Without the App Group entitlement (an
    /// unsigned build) the snapshot falls back to the app's own Caches directory and the
    /// widgets show "connect".
    public static func standard(
        deviceName: String?,
        snapshotWritten: @escaping @MainActor () -> Void = {}
    ) -> StoredPersistence {
        let fileManager = FileManager.default
        let caches = (try? fileManager.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? fileManager.temporaryDirectory
        guard let group = AppGroup.snapshotDirectory(fileManager: fileManager) else {
            // The widgets cannot read this directory, so there is nothing to reload.
            return StoredPersistence(preferences: RemotePreferences(), snapshotDirectory: caches, deviceName: deviceName)
        }
        // Builds before the App Group kept the snapshot in the app's own Caches. It is only
        // a regenerable copy, so drop it rather than migrate it.
        removeLegacySnapshot(in: caches, unlessSameAs: group)
        return StoredPersistence(
            preferences: RemotePreferences(),
            snapshotDirectory: group,
            deviceName: deviceName,
            snapshotWritten: snapshotWritten
        )
    }

    nonisolated static func removeLegacySnapshot(in legacy: URL, unlessSameAs current: URL) {
        guard canonicalPath(legacy) != canonicalPath(current) else { return }
        try? SnapshotCache(directory: legacy).write(nil)
    }

    nonisolated private static func canonicalPath(_ url: URL) -> String {
        var path = url.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        return path
    }

    nonisolated static let installMarkerKey = "install_marker"

    /// Keychain items survive uninstalling the app, user defaults do not. On the first
    /// launch of a fresh install (no marker in `defaults`), remove any secret and device
    /// token a previous install left, so a reinstall starts unconfigured as on Android.
    nonisolated public static func clearSecretsOnFreshInstall(_ secrets: any SecureStore, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: installMarkerKey) else { return }
        secrets.clearSecret()
        secrets.clearDeviceToken()
        defaults.set(true, forKey: installMarkerKey)
    }

    public var hubUrl: String {
        get { preferences.hubUrl }
        set { preferences.hubUrl = newValue }
    }

    public var islandEnabled: Bool {
        get { preferences.island }
        set { preferences.island = newValue }
    }

    public var failureCount: Int {
        get { preferences.failures }
        set { preferences.failures = newValue }
    }

    public func loadLimitLayout() -> LimitLayout { preferences.limitLayout }
    public func saveLimitLayout(_ layout: LimitLayout) { preferences.limitLayout = layout }
    public func readSnapshot() -> StatsSnapshot? { snapshots.read() }
    public func writeSnapshot(_ snapshot: StatsSnapshot?) {
        do {
            try snapshots.write(snapshot)
            snapshotWritten()
        } catch {
            // Only the offline copy is lost; the next changed frame writes it again.
        }
    }
    public func readBinding() -> HubLinkBinding? { link.readBinding() }
    public func writeBinding(_ binding: HubLinkBinding) { link.writeBinding(binding) }
    public func clearBinding() { link.clearBinding() }
    public func readLastGoodUrl() -> String? { link.readLastGoodUrl() }
    public func writeLastGoodUrl(_ url: String) { _ = link.writeLastGoodUrl(url) }
    public func clearLastGoodUrl() { link.clearLastGoodUrl() }
    public func ensureDeviceId() -> String { link.ensureDeviceId() }
    public func deviceName() -> String { link.deviceName }
}
