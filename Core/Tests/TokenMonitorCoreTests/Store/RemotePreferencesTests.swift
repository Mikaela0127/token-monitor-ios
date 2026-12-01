import Foundation
import Testing
import TokenMonitorCore

@Suite struct RemotePreferencesTests {
    private func withIsolatedDefaults(_ body: (UserDefaults, String, RemotePreferences) throws -> Void) throws {
        let suiteName = "TokenMonitorCoreTests.RemotePreferences.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try body(defaults, suiteName, RemotePreferences(defaults: defaults))
    }

    @Test func keyNamesMatchAndroid() {
        #expect(RemotePreferences.Key.hubUrl == "hub_url")
        #expect(RemotePreferences.Key.island == "island")
        #expect(RemotePreferences.Key.failures == "failures")
        #expect(RemotePreferences.Key.hubLink == "hub_link")
        #expect(RemotePreferences.Key.hubLinkLastUrl == "hub_link_last_url")
        #expect(RemotePreferences.Key.deviceId == "device_id")
        #expect(RemotePreferences.Key.limitsHidden == "limits_hidden")
        #expect(RemotePreferences.Key.limitsOrder == "limits_order")
        #expect(RemotePreferences.Key.limitsWindowsShown == "limits_windows_shown")
        #expect(RemotePreferences.Key.limitsWindowsHidden == "limits_windows_hidden")
    }

    @Test func defaultsWhenEmpty() throws {
        try withIsolatedDefaults { _, _, prefs in
            #expect(prefs.hubUrl == "")
            #expect(prefs.island == false)
            #expect(prefs.failures == 0)
            #expect(prefs.hubLink == nil)
            #expect(prefs.hubLinkLastUrl == nil)
            #expect(prefs.deviceId == nil)
            #expect(prefs.limitLayout == LimitLayout())
        }
    }

    @Test func roundTripsScalarAndOptionalKeys() throws {
        try withIsolatedDefaults { defaults, _, prefs in
            prefs.hubUrl = "https://hub.example"
            #expect(prefs.hubUrl == "https://hub.example")
            #expect(defaults.object(forKey: "hub_url") as? String == "https://hub.example")

            prefs.island = true
            #expect(prefs.island == true)
            #expect(defaults.object(forKey: "island") as? Bool == true)
            prefs.island = false
            #expect(prefs.island == false)

            prefs.failures = 3
            #expect(prefs.failures == 3)
            #expect(defaults.object(forKey: "failures") as? Int == 3)
            prefs.failures = -4
            #expect(prefs.failures == 0)

            prefs.hubLink = #"{"v":1}"#
            #expect(prefs.hubLink == #"{"v":1}"#)
            prefs.hubLink = nil
            #expect(prefs.hubLink == nil)
            #expect(defaults.object(forKey: "hub_link") == nil)

            prefs.hubLinkLastUrl = "http://192.168.1.5:17321"
            #expect(prefs.hubLinkLastUrl == "http://192.168.1.5:17321")
            prefs.hubLinkLastUrl = nil
            #expect(prefs.hubLinkLastUrl == nil)
            #expect(defaults.object(forKey: "hub_link_last_url") == nil)

            prefs.deviceId = "ios-0123456789abcdef"
            #expect(prefs.deviceId == "ios-0123456789abcdef")
            prefs.deviceId = nil
            #expect(prefs.deviceId == nil)
            #expect(defaults.object(forKey: "device_id") == nil)
        }
    }

    @Test func corruptAndWrongTypeValuesFallBackToDefaults() throws {
        try withIsolatedDefaults { defaults, _, prefs in
            defaults.set(42, forKey: RemotePreferences.Key.hubUrl)
            #expect(prefs.hubUrl == "")
            defaults.set(Data([0x01, 0x02]), forKey: RemotePreferences.Key.hubUrl)
            #expect(prefs.hubUrl == "")

            defaults.set("true", forKey: RemotePreferences.Key.island)
            #expect(prefs.island == false)

            defaults.set("5", forKey: RemotePreferences.Key.failures)
            #expect(prefs.failures == 0)
            defaults.set(3.5, forKey: RemotePreferences.Key.failures)
            #expect(prefs.failures == 0)
            defaults.set(-7, forKey: RemotePreferences.Key.failures)
            #expect(prefs.failures == 0)

            defaults.set(123, forKey: RemotePreferences.Key.hubLink)
            defaults.set(true, forKey: RemotePreferences.Key.hubLinkLastUrl)
            defaults.set(["bad"], forKey: RemotePreferences.Key.deviceId)
            #expect(prefs.hubLink == nil)
            #expect(prefs.hubLinkLastUrl == nil)
            #expect(prefs.deviceId == nil)

            defaults.set(99, forKey: RemotePreferences.Key.limitsHidden)
            defaults.set(true, forKey: RemotePreferences.Key.limitsOrder)
            defaults.set(Data([0xFF]), forKey: RemotePreferences.Key.limitsWindowsShown)
            defaults.set(["a"], forKey: RemotePreferences.Key.limitsWindowsHidden)
            #expect(prefs.limitLayout == LimitLayout())
        }
    }

    @Test func limitLayoutEncodingMatchesAndroid() throws {
        try withIsolatedDefaults { defaults, _, prefs in
            let provider = LimitProvider(
                provider: "antigravity",
                status: "ok",
                stale: false,
                planLabel: "Pro",
                accountKey: "sha256:cc",
                windows: [
                    LimitWindow(label: "Gemini 5-hour", kind: "session", usedPercent: 10),
                    LimitWindow(label: "Gemini weekly", kind: "weekly", usedPercent: 20),
                    LimitWindow(label: "Daily", kind: "daily", usedPercent: 5),
                ]
            )
            let layout = LimitLayout(
                hidden: ["codex|sha256:aa", "claude"],
                order: ["gemini", "claude", "codex|sha256:aa"]
            )
                .withWindow(provider, provider.windows[0], visible: false)
                .withWindow(provider, provider.windows[2], visible: true)

            prefs.limitLayout = layout

            #expect(defaults.object(forKey: "limits_hidden") as? String == "claude\ncodex|sha256:aa")
            #expect(defaults.object(forKey: "limits_order") as? String == "gemini\nclaude\ncodex|sha256:aa")
            #expect(
                defaults.object(forKey: "limits_windows_shown") as? String
                    == "antigravity|sha256:cc\tdaily\tDaily"
            )
            #expect(
                defaults.object(forKey: "limits_windows_hidden") as? String
                    == "antigravity|sha256:cc\tsession\tGemini 5-hour"
            )
            #expect(prefs.limitLayout == layout)

            prefs.limitLayout = LimitLayout()
            #expect(defaults.object(forKey: "limits_hidden") as? String == "")
            #expect(defaults.object(forKey: "limits_order") as? String == "")
            #expect(defaults.object(forKey: "limits_windows_shown") as? String == "")
            #expect(defaults.object(forKey: "limits_windows_hidden") as? String == "")
            #expect(prefs.limitLayout == LimitLayout())
        }
    }

    @Test func limitLayoutDecodesAndroidNewlineListsWithBlanksAndDuplicates() throws {
        try withIsolatedDefaults { defaults, _, prefs in
            defaults.set("\nclaude\n   \ncodex|sha256:aa\nclaude\n", forKey: "limits_hidden")
            defaults.set("gemini\n\nclaude\ngemini\ncodex\n", forKey: "limits_order")
            defaults.set("\nclaude\tdaily\tDaily\n", forKey: "limits_windows_shown")
            defaults.set("  \ncodex\tsession\t5h\n  ", forKey: "limits_windows_hidden")

            let loaded = prefs.limitLayout
            #expect(loaded.hidden == ["claude", "codex|sha256:aa"])
            #expect(loaded.order == ["gemini", "claude", "codex"])
            #expect(loaded.windowsShown == ["claude\tdaily\tDaily"])
            #expect(loaded.windowsHidden == ["codex\tsession\t5h"])
        }
    }

    @Test func writesOnlyKnownNonSecretKeys() throws {
        try withIsolatedDefaults { defaults, suiteName, prefs in
            prefs.hubUrl = "https://hub.example"
            prefs.island = true
            prefs.failures = 1
            prefs.hubLink = #"{"v":1}"#
            prefs.hubLinkLastUrl = "http://192.168.1.5:17321"
            prefs.deviceId = "ios-0123456789abcdef"
            prefs.limitLayout = LimitLayout(hidden: ["claude"], order: ["codex"])

            let domain = try #require(defaults.persistentDomain(forName: suiteName))
            let expectedKeys: Set<String> = [
                "hub_url",
                "island",
                "failures",
                "hub_link",
                "hub_link_last_url",
                "device_id",
                "limits_hidden",
                "limits_order",
                "limits_windows_shown",
                "limits_windows_hidden",
            ]
            #expect(Set(domain.keys) == expectedKeys)
            for key in domain.keys {
                #expect(!key.contains("secret"))
                #expect(!key.contains("token"))
            }
        }
    }

    @Test func sendableAcrossTasks() async throws {
        let suiteName = "TokenMonitorCoreTests.RemotePreferences.Sendable.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = RemotePreferences(defaults: defaults)

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                prefs.hubUrl = "https://hub.example"
                prefs.limitLayout = LimitLayout(hidden: ["claude"], order: ["codex", "claude"])
            }
        }

        #expect(prefs.hubUrl == "https://hub.example")
        #expect(prefs.limitLayout == LimitLayout(hidden: ["claude"], order: ["codex", "claude"]))
    }
}
