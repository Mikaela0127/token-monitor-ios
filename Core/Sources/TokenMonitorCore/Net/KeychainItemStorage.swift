import Foundation
import Security

/// `SecureItemStorage` in the Keychain: generic-password items under one fixed service,
/// readable after the first unlock, on this device only, never synchronised to iCloud.
/// Deliberately thin; the logic is in `ItemSecureStore` and is tested against memory.
///
/// Uses the data-protection keychain (`kSecUseDataProtectionKeychain`) on every platform.
/// On macOS that needs a signed binary with a keychain access group entitlement; an
/// unsigned macOS process gets `errSecMissingEntitlement` and every write returns false.
public struct KeychainItemStorage: SecureItemStorage {
    public static let service = "TokenMonitor.hub-credentials"

    public init() {}

    private func query(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    public func read(account: String) -> Data? {
        var request = query(account: account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    public func write(_ data: Data, account: String) -> Bool {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let update = { SecItemUpdate(query(account: account) as CFDictionary, attributes as CFDictionary) }
        let status = update()
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        let item = query(account: account).merging(attributes) { _, new in new }
        switch SecItemAdd(item as CFDictionary, nil) {
        case errSecSuccess:
            return true
        case errSecDuplicateItem:
            // A concurrent write added the item between this update and this add.
            return update() == errSecSuccess
        default:
            return false
        }
    }

    public func delete(account: String) {
        SecItemDelete(query(account: account) as CFDictionary)
    }
}
