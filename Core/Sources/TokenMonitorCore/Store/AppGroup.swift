import Foundation

/// The App Group the app and its widget extension share. It holds only the cached
/// snapshot (usage numbers, no hub URL, no secret, no device token). Secrets stay in the
/// app's own Keychain access group, which the widget extension cannot read.
///
/// The identifier must match `com.apple.security.application-groups` in
/// `TokenMonitor.entitlements` and `TokenMonitorWidgets.entitlements`.
public enum AppGroup {
    public static let identifier = "group.io.github.mikaela0127.tokenmonitor"

    /// `Library/Caches` inside the group container, or nil when the process has no
    /// App Group entitlement (an unsigned build). Caches: the snapshot is regenerated from
    /// the hub, so it stays out of backups, as it did in the app's own Caches directory.
    public static func snapshotDirectory(fileManager: FileManager = .default) -> URL? {
        guard let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            return nil
        }
        return container
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Caches", isDirectory: true)
    }
}
