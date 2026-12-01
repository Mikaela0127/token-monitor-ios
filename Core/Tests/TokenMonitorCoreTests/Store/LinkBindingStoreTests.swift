import Foundation
import Testing
import TokenMonitorCore

@Suite struct LinkBindingStoreTests {
    private let hubId = "0123456789abcdef"

    private func withIsolatedStore(
        deviceName: String? = nil,
        _ body: (UserDefaults, String, RemotePreferences, LinkBindingStore) throws -> Void
    ) throws {
        let suiteName = "TokenMonitorCoreTests.LinkBindingStore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = RemotePreferences(defaults: defaults)
        let store = LinkBindingStore(preferences: prefs, deviceName: deviceName)
        try body(defaults, suiteName, prefs, store)
    }

    @Test func defaultsWhenEmpty() throws {
        try withIsolatedStore { _, _, _, store in
            #expect(store.readBinding() == nil)
            #expect(store.readLastGoodUrl() == nil)
            #expect(store.deviceName == "iOS")
        }
    }

    @Test func bindingRoundTripsAndClears() throws {
        try withIsolatedStore { defaults, _, _, store in
            let binding = HubLinkBinding(
                hubId: hubId,
                hubName: "Studio Mac",
                port: 17321,
                candidates: ["192.168.1.5:17321", "10.0.0.8:17321"],
                pairedAt: "2026-11-30T12:00:00.000Z"
            )

            store.writeBinding(binding)
            #expect(store.readBinding() == binding)
            let raw = try #require(defaults.object(forKey: RemotePreferences.Key.hubLink) as? String)
            #expect(raw == HubLinkBindingJson.encode(binding))
            #expect(!raw.contains("tmk_"))
            #expect(!raw.contains("token"))
            #expect(!raw.contains("secret"))

            let id = store.ensureDeviceId()
            #expect(store.writeLastGoodUrl("http://192.168.1.5:17321"))

            store.clearBinding()
            #expect(store.readBinding() == nil)
            #expect(defaults.object(forKey: RemotePreferences.Key.hubLink) == nil)
            #expect(store.readLastGoodUrl() == "http://192.168.1.5:17321")
            #expect(store.ensureDeviceId() == id)
        }
    }

    @Test func corruptBindingsReadAsNil() throws {
        try withIsolatedStore { defaults, _, _, store in
            for bad in ["", "   ", "not json", "{}", #"{"hubId":"nope","port":17321}"#, #"{"hubId":"\#(hubId)","port":0}"#] {
                defaults.set(bad, forKey: RemotePreferences.Key.hubLink)
                #expect(store.readBinding() == nil)
            }
            defaults.set(42, forKey: RemotePreferences.Key.hubLink)
            #expect(store.readBinding() == nil)
        }
    }

    @Test func lastGoodUrlNormalizesRejectsInvalidAndClears() throws {
        try withIsolatedStore { defaults, _, _, store in
            #expect(store.writeLastGoodUrl("  HTTP://192.168.1.5:17321///  "))
            #expect(store.readLastGoodUrl() == "http://192.168.1.5:17321")
            #expect(defaults.object(forKey: RemotePreferences.Key.hubLinkLastUrl) as? String == "http://192.168.1.5:17321")

            let rejected = [
                "",
                "   ",
                "not a url",
                "ftp://hub.example",
                "https://user:pass@hub.example",
                "https://hub.example?secret=s3cr3t",
                "https://hub.example#fragment",
                "http://192.168.001.005:17321",
                "https://hub.example/%3Fsecret=1",
            ]
            for url in rejected {
                #expect(!store.writeLastGoodUrl(url))
                #expect(store.readLastGoodUrl() == "http://192.168.1.5:17321")
            }

            defaults.set("https://hub.example?token=tmk_abc", forKey: RemotePreferences.Key.hubLinkLastUrl)
            #expect(store.readLastGoodUrl() == nil)

            defaults.set(99, forKey: RemotePreferences.Key.hubLinkLastUrl)
            #expect(store.readLastGoodUrl() == nil)

            defaults.set("  HTTPS://hub.example/base/ ", forKey: RemotePreferences.Key.hubLinkLastUrl)
            #expect(store.readLastGoodUrl() == "https://hub.example/base")

            store.clearLastGoodUrl()
            #expect(store.readLastGoodUrl() == nil)
            #expect(defaults.object(forKey: RemotePreferences.Key.hubLinkLastUrl) == nil)
        }
    }

    @Test func clearLinkClearsBindingAndUrlButKeepsDeviceId() throws {
        try withIsolatedStore { _, _, _, store in
            let id = store.ensureDeviceId()
            store.writeBinding(
                HubLinkBinding(
                    hubId: hubId,
                    hubName: "Desk",
                    port: 17321,
                    candidates: ["192.168.1.5:17321"],
                    pairedAt: "2026-11-30T12:00:00.000Z"
                )
            )
            #expect(store.writeLastGoodUrl("http://192.168.1.5:17321"))

            store.clearLink()
            #expect(store.readBinding() == nil)
            #expect(store.readLastGoodUrl() == nil)
            #expect(store.ensureDeviceId() == id)
        }
    }

    @Test func ensureDeviceIdGeneratesStableIdMatchingAndroidFormat() throws {
        try withIsolatedStore { defaults, _, prefs, store in
            let first = store.ensureDeviceId()
            #expect(first.hasPrefix("ios-"))
            let suffix = String(first.dropFirst(4))
            #expect(suffix.count == 16)
            #expect(suffix.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) })
            #expect(LinkBindingStore.isValidDeviceId(first))
            #expect(defaults.object(forKey: RemotePreferences.Key.deviceId) as? String == first)

            #expect(store.ensureDeviceId() == first)
            let reopened = LinkBindingStore(preferences: prefs)
            #expect(reopened.ensureDeviceId() == first)

            try withIsolatedStore { _, _, _, otherStore in
                #expect(otherStore.ensureDeviceId() != first)
            }
        }
    }

    @Test func ensureDeviceIdPreservesValidStoredIdAndReplacesCorruptValues() throws {
        try withIsolatedStore { defaults, _, _, store in
            defaults.set("custom.device_1:a-b", forKey: RemotePreferences.Key.deviceId)
            #expect(store.ensureDeviceId() == "custom.device_1:a-b")

            let invalidValues: [Any] = [
                "",
                "   ",
                "has space",
                "has/slash",
                "caf\u{E9}",
                String(repeating: "a", count: 65),
                123,
            ]
            for invalid in invalidValues {
                defaults.set(invalid, forKey: RemotePreferences.Key.deviceId)
                let regenerated = store.ensureDeviceId()
                #expect(regenerated.hasPrefix("ios-"))
                #expect(regenerated.count == 20)
                #expect(LinkBindingStore.isValidDeviceId(regenerated))
            }
        }
    }

    @Test func deviceNameSanitizationMatchesAndroidRules() throws {
        try withIsolatedStore(deviceName: "iPhone 16 Pro") { _, _, _, store in
            #expect(store.deviceName == "iPhone 16 Pro")
        }
        #expect(LinkBindingStore.sanitizeDeviceName(nil) == "iOS")
        #expect(LinkBindingStore.sanitizeDeviceName("") == "iOS")
        #expect(LinkBindingStore.sanitizeDeviceName("   \n\t  ") == "iOS")
        #expect(LinkBindingStore.sanitizeDeviceName("📱✨") == "iOS")
        #expect(LinkBindingStore.sanitizeDeviceName("  My\niPhone\t16 📱  ") == "MyiPhone16")
        let paddedLong = "   " + String(repeating: "a", count: 95) + "   "
        #expect(LinkBindingStore.sanitizeDeviceName(paddedLong) == String(repeating: "a", count: 80))
    }

    @Test func writesNoSecretsToUserDefaults() throws {
        try withIsolatedStore(deviceName: "iPhone 16") { defaults, suiteName, _, store in
            _ = store.ensureDeviceId()
            store.writeBinding(
                HubLinkBinding(
                    hubId: hubId,
                    hubName: "Studio Mac",
                    port: 17321,
                    candidates: ["192.168.1.5:17321"],
                    pairedAt: "2026-11-30T12:00:00.000Z"
                )
            )
            #expect(store.writeLastGoodUrl("http://192.168.1.5:17321"))

            let domain = try #require(defaults.persistentDomain(forName: suiteName))
            #expect(Set(domain.keys) == ["hub_link", "hub_link_last_url", "device_id"])
            for (key, value) in domain {
                #expect(!key.contains("secret"))
                #expect(!key.contains("token"))
                if let text = value as? String {
                    #expect(!text.contains("tmk_"))
                    #expect(!text.contains("secret"))
                }
            }
        }
    }

    @Test func concurrentEnsureDeviceIdReturnsSameId() async throws {
        let suiteName = "TokenMonitorCoreTests.LinkBindingStore.Concurrent.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LinkBindingStore(preferences: RemotePreferences(defaults: defaults))
        let ids = await withTaskGroup(of: String.self) { group in
            for _ in 0..<8 {
                group.addTask { store.ensureDeviceId() }
            }
            var collected: [String] = []
            for await id in group {
                collected.append(id)
            }
            return collected
        }

        #expect(ids.count == 8)
        #expect(Set(ids).count == 1)
    }
}
