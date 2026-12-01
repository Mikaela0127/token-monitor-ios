import Foundation

/// Persists the non-secret half of a phone -> desktop LAN link: the binding JSON, the
/// last working hub URL, and the stable per-install device id. The device token and
/// shared secret live in `SecureStore` and are never handled here.
public final class LinkBindingStore: Sendable {
    public static let defaultDeviceName = "iOS"

    private static let deviceIdPrefix = "ios-"
    private static let deviceIdRandomLength = 16
    private static let deviceIdMaxLength = 64
    private static let maxDeviceNameLength = 80
    private static let hexAlphabet: [UInt8] = Array("0123456789abcdef".utf8)

    private let preferences: RemotePreferences
    private let deviceIdLock = NSLock()

    /// Sanitized device display name supplied by the caller (ASCII 32..126, trimmed,
    /// capped at 80 characters, falling back to `defaultDeviceName`).
    public let deviceName: String

    public init(preferences: RemotePreferences = RemotePreferences(), deviceName: String? = nil) {
        self.preferences = preferences
        self.deviceName = Self.sanitizeDeviceName(deviceName)
    }

    public func readBinding() -> HubLinkBinding? {
        HubLinkBindingJson.decode(preferences.hubLink)
    }

    public func writeBinding(_ binding: HubLinkBinding) {
        preferences.hubLink = HubLinkBindingJson.encode(binding)
    }

    public func clearBinding() {
        preferences.hubLink = nil
    }

    public func readLastGoodUrl() -> String? {
        preferences.hubLinkLastUrl.flatMap(normalizeHubUrl)
    }

    /// Saves `url` after normalizing it with `normalizeHubUrl`. Rejects invalid URLs
    /// without altering any previously stored value.
    @discardableResult
    public func writeLastGoodUrl(_ url: String) -> Bool {
        guard let normalized = normalizeHubUrl(url) else { return false }
        preferences.hubLinkLastUrl = normalized
        return true
    }

    public func clearLastGoodUrl() {
        preferences.hubLinkLastUrl = nil
    }

    /// Clears the stored binding and last good URL while keeping the stable device id.
    public func clearLink() {
        clearBinding()
        clearLastGoodUrl()
    }

    /// Stable id sent as `deviceId` to `POST /api/pair`; generated once and reused for
    /// later pairings.
    public func ensureDeviceId() -> String {
        deviceIdLock.withLock {
            if let stored = preferences.deviceId, Self.isValidDeviceId(stored) {
                return stored
            }
            let id = Self.generateDeviceId()
            preferences.deviceId = id
            return id
        }
    }

    /// Matches Android's `^[A-Za-z0-9._:-]{1,64}$`.
    public static func isValidDeviceId(_ raw: String) -> Bool {
        let bytes = raw.utf8
        guard (1...deviceIdMaxLength).contains(bytes.count) else { return false }
        return bytes.allSatisfy { byte in
            (0x30...0x39).contains(byte)
                || (0x41...0x5A).contains(byte)
                || (0x61...0x7A).contains(byte)
                || byte == 0x2E
                || byte == 0x5F
                || byte == 0x3A
                || byte == 0x2D
        }
    }

    /// Mirrors Android's `LinkStore.deviceName()` sanitization without depending on UIKit.
    public static func sanitizeDeviceName(_ raw: String?, fallback: String = defaultDeviceName) -> String {
        guard let raw else { return fallback }
        var bytes = raw.unicodeScalars
            .filter { $0.value >= 32 && $0.value <= 126 }
            .map { UInt8($0.value) }[...]
        while bytes.first == 0x20 { bytes = bytes.dropFirst() }
        while bytes.last == 0x20 { bytes = bytes.dropLast() }
        if bytes.isEmpty { return fallback }
        return String(decoding: bytes.prefix(maxDeviceNameLength), as: UTF8.self)
    }

    private static func generateDeviceId() -> String {
        var generator = SystemRandomNumberGenerator()
        var bytes = Array(deviceIdPrefix.utf8)
        bytes.reserveCapacity(bytes.count + deviceIdRandomLength)
        for _ in 0..<(deviceIdRandomLength / 2) {
            let value = UInt8.random(in: 0...255, using: &generator)
            bytes.append(hexAlphabet[Int(value >> 4)])
            bytes.append(hexAlphabet[Int(value & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
