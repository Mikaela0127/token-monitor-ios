import Foundation

/// Non-secret user preferences backed by `UserDefaults`, using the same keys and
/// encodings as the Android app's `RemotePreferences`. Secrets (hub shared secret and
/// device token) never live here; they belong in `SecureStore`.
public final class RemotePreferences: @unchecked Sendable {
    public enum Key {
        public static let hubUrl = "hub_url"
        public static let island = "island"
        public static let failures = "failures"
        public static let hubLink = "hub_link"
        public static let hubLinkLastUrl = "hub_link_last_url"
        public static let deviceId = "device_id"
        public static let limitsHidden = "limits_hidden"
        public static let limitsOrder = "limits_order"
        public static let limitsWindowsShown = "limits_windows_shown"
        public static let limitsWindowsHidden = "limits_windows_hidden"
    }

    private let defaults: UserDefaults
    private let layoutLock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var hubUrl: String {
        get { defaults.object(forKey: Key.hubUrl) as? String ?? "" }
        set { defaults.set(newValue, forKey: Key.hubUrl) }
    }

    public var island: Bool {
        get { defaults.object(forKey: Key.island) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Key.island) }
    }

    public var failures: Int {
        get { max(0, (defaults.object(forKey: Key.failures) as? Int) ?? 0) }
        set { defaults.set(max(0, newValue), forKey: Key.failures) }
    }

    public var hubLink: String? {
        get { defaults.object(forKey: Key.hubLink) as? String }
        set { setOptionalString(newValue, forKey: Key.hubLink) }
    }

    public var hubLinkLastUrl: String? {
        get { defaults.object(forKey: Key.hubLinkLastUrl) as? String }
        set { setOptionalString(newValue, forKey: Key.hubLinkLastUrl) }
    }

    public var deviceId: String? {
        get { defaults.object(forKey: Key.deviceId) as? String }
        set { setOptionalString(newValue, forKey: Key.deviceId) }
    }

    public var limitLayout: LimitLayout {
        get {
            layoutLock.withLock {
                LimitLayout.decode(
                    hidden: defaults.object(forKey: Key.limitsHidden) as? String,
                    order: defaults.object(forKey: Key.limitsOrder) as? String,
                    windowsShown: defaults.object(forKey: Key.limitsWindowsShown) as? String,
                    windowsHidden: defaults.object(forKey: Key.limitsWindowsHidden) as? String
                )
            }
        }
        set {
            layoutLock.withLock {
                defaults.set(LimitLayout.encodeHidden(newValue), forKey: Key.limitsHidden)
                defaults.set(LimitLayout.encodeOrder(newValue), forKey: Key.limitsOrder)
                defaults.set(LimitLayout.encodeWindowsShown(newValue), forKey: Key.limitsWindowsShown)
                defaults.set(LimitLayout.encodeWindowsHidden(newValue), forKey: Key.limitsWindowsHidden)
            }
        }
    }

    private func setOptionalString(_ value: String?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
