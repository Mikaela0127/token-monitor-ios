import Foundation
import Testing
@testable import TokenMonitorCore

/// Store logic through memory only; the real Keychain is never touched.
@Suite struct SecureStoreTests {
    @Test func secretIsReturnedOnlyForItsExactUrl() {
        let store = InMemorySecureStore()
        #expect(store.readFor(url: "https://hub.example") == nil)
        #expect(store.readBound() == nil)
        #expect(store.write(secret: "s1", url: "https://hub.example"))
        #expect(store.readFor(url: "https://hub.example") == "s1")
        #expect(store.readFor(url: "https://hub.example/") == nil)
        #expect(store.readFor(url: "https://HUB.example") == nil)
        #expect(store.readFor(url: "http://hub.example") == nil)
        let bound = store.readBound()
        #expect(bound?.url == "https://hub.example")
        #expect(bound?.secret == "s1")
    }

    @Test func urlComparisonIsByExactScalars() {
        let store = InMemorySecureStore()
        store.write(secret: "s", url: "https://caf\u{E9}.example")
        // Canonically equivalent, but not the same bytes.
        #expect(store.readFor(url: "https://cafe\u{301}.example") == nil)
        #expect(store.readFor(url: "https://caf\u{E9}.example") == "s")
    }

    @Test func aNewPairReplacesTheOldOneAsAWhole() {
        let store = InMemorySecureStore()
        store.write(secret: "old", url: "https://a.example")
        store.write(secret: "new", url: "https://b.example")
        #expect(store.readFor(url: "https://a.example") == nil)
        #expect(store.readFor(url: "https://b.example") == "new")
    }

    @Test func aFailedWriteKeepsTheEarlierPair() {
        let storage = InMemoryItemStorage()
        let store = ItemSecureStore(storage: storage)
        store.write(secret: "old", url: "https://a.example")
        storage.failWrites = true
        #expect(!store.write(secret: "new", url: "https://b.example"))
        #expect(store.readFor(url: "https://a.example") == "old")
        #expect(store.readFor(url: "https://b.example") == nil)
    }

    @Test func emptyOrCorruptRecordsReadAsNothing() {
        let storage = InMemoryItemStorage()
        let store = ItemSecureStore(storage: storage)
        store.write(secret: "", url: "https://a.example")
        #expect(store.readFor(url: "https://a.example") == nil)
        #expect(store.readBound() == nil)
        store.write(secret: "s", url: "")
        #expect(store.readFor(url: "") == nil)
        #expect(store.readBound() == nil)
        _ = storage.write(Data("not json".utf8), account: "hub_secret")
        #expect(store.readBound() == nil)
        _ = storage.write(Data([0x74, 0xFF, 0x6B]), account: "device_token")
        #expect(store.readDeviceToken() == nil)
    }

    @Test func secretAndUrlAreOneItem() throws {
        let storage = InMemoryItemStorage()
        let store = ItemSecureStore(storage: storage)
        store.write(secret: "s", url: "https://a.example")
        let data = try #require(storage.read(account: "hub_secret"))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(object == ["url": "https://a.example", "secret": "s"])
    }

    @Test func deviceTokenRoundTrip() {
        let store = InMemorySecureStore()
        #expect(store.readDeviceToken() == nil)
        #expect(store.writeDeviceToken("tok"))
        #expect(store.readDeviceToken() == "tok")
        store.writeDeviceToken("")
        #expect(store.readDeviceToken() == nil)
        store.writeDeviceToken("tok2")
        store.clearDeviceToken()
        #expect(store.readDeviceToken() == nil)
        // The device token is independent of the shared secret.
        store.write(secret: "s", url: "https://a.example")
        store.clearDeviceToken()
        #expect(store.readFor(url: "https://a.example") == "s")
    }

    @Test func keychainStoreUsesTheFixedService() {
        // Only constants: constructing the store does not touch the Keychain.
        _ = KeychainSecureStore()
        #expect(KeychainItemStorage.service == "TokenMonitor.hub-credentials")
    }
}
