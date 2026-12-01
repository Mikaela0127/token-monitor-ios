import Foundation

/// Storage for hub credentials. Port of the Android `SecureStore`
/// (EncryptedSharedPreferences), without its `bindUnboundSecret` migration: no iOS build
/// ever saved a secret without its URL.
public protocol SecureStore: Sendable {
    /// The shared secret for the manual URL + secret path, only if it was saved for exactly
    /// `url`. Secret and URL are one stored item, so a failed or interrupted save can never
    /// pair one hub's secret with another hub's address.
    func readFor(url: String) -> String?

    /// The saved (url, secret) pair, or nil if there is none.
    func readBound() -> BoundCredential?

    /// Saves the secret together with its URL, replacing any earlier pair. False if it
    /// could not be saved (the earlier pair is then unchanged).
    @discardableResult
    func write(secret: String, url: String) -> Bool

    /// Revocable, read-only token issued by `POST /api/pair` for a linked device.
    func readDeviceToken() -> String?

    @discardableResult
    func writeDeviceToken(_ token: String) -> Bool

    func clearDeviceToken()

    /// Removes the saved (url, secret) pair.
    func clearSecret()
}

/// Raw item storage under a few fixed account names. Kept minimal so the Keychain wrapper
/// stays thin and all logic lives in `ItemSecureStore`, which tests run against memory.
public protocol SecureItemStorage: Sendable {
    func read(account: String) -> Data?
    /// Creates or replaces the item in one operation.
    func write(_ data: Data, account: String) -> Bool
    func delete(account: String)
}

/// `SecureStore` logic on top of a `SecureItemStorage`.
public struct ItemSecureStore<Storage: SecureItemStorage>: SecureStore {
    static var secretAccount: String { "hub_secret" }
    static var deviceTokenAccount: String { "device_token" }

    /// The secret and its URL, stored as one item.
    private struct BoundSecret: Codable {
        var url: String
        var secret: String
    }

    let storage: Storage

    public init(storage: Storage) {
        self.storage = storage
    }

    private func bound() -> BoundSecret? {
        guard let data = storage.read(account: Self.secretAccount),
              let record = try? JSONDecoder().decode(BoundSecret.self, from: data),
              !record.url.isEmpty, !record.secret.isEmpty
        else { return nil }
        return record
    }

    public func readFor(url: String) -> String? {
        guard let record = bound() else { return nil }
        // Exact bytes, not Swift's canonical-equivalence String ==.
        return record.url.utf8.elementsEqual(url.utf8) ? record.secret : nil
    }

    public func readBound() -> BoundCredential? {
        bound().map { BoundCredential(url: $0.url, secret: $0.secret) }
    }

    @discardableResult
    public func write(secret: String, url: String) -> Bool {
        guard let data = try? JSONEncoder().encode(BoundSecret(url: url, secret: secret)) else { return false }
        return storage.write(data, account: Self.secretAccount)
    }

    public func readDeviceToken() -> String? {
        // Invalid UTF-8 reads as nothing, like a corrupt secret record.
        guard let data = storage.read(account: Self.deviceTokenAccount),
              let token = String(data: data, encoding: .utf8), !token.isEmpty
        else { return nil }
        return token
    }

    @discardableResult
    public func writeDeviceToken(_ token: String) -> Bool {
        storage.write(Data(token.utf8), account: Self.deviceTokenAccount)
    }

    public func clearSecret() {
        storage.delete(account: Self.secretAccount)
    }

    public func clearDeviceToken() {
        storage.delete(account: Self.deviceTokenAccount)
    }
}

/// Credentials in the Keychain, this device only, never synchronised.
public typealias KeychainSecureStore = ItemSecureStore<KeychainItemStorage>

/// Credentials in memory, for tests and previews.
public typealias InMemorySecureStore = ItemSecureStore<InMemoryItemStorage>

extension ItemSecureStore where Storage == KeychainItemStorage {
    public init() {
        self.init(storage: KeychainItemStorage())
    }
}

extension ItemSecureStore where Storage == InMemoryItemStorage {
    public init() {
        self.init(storage: InMemoryItemStorage())
    }
}

/// In-memory `SecureItemStorage`. `failWrites` simulates a Keychain write failure.
public final class InMemoryItemStorage: SecureItemStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    private var writesFail = false

    public init() {}

    public var failWrites: Bool {
        get { lock.withLock { writesFail } }
        set { lock.withLock { writesFail = newValue } }
    }

    public func read(account: String) -> Data? {
        lock.withLock { items[account] }
    }

    public func write(_ data: Data, account: String) -> Bool {
        lock.withLock {
            if writesFail { return false }
            items[account] = data
            return true
        }
    }

    public func delete(account: String) {
        lock.withLock { _ = items.removeValue(forKey: account) }
    }
}

/// A saved hub URL with its shared secret. A tuple cannot redact itself, so this struct
/// keeps the secret out of `description`, `debugDescription` and the mirror (`print`,
/// `dump`, interpolation, failed test expectations).
public struct BoundCredential: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let url: String
    public let secret: String

    public init(url: String, secret: String) {
        self.url = url
        self.secret = secret
    }

    public var description: String { "BoundCredential(url: \(url), secret: <redacted>)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror {
        Mirror(self, children: ["url": url, "secret": "<redacted>"], displayStyle: .struct)
    }
}
