import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../LimitLayoutTest.kt.
@Suite struct LimitLayoutTests {
    private static func provider(_ id: String, _ used: Double?, account: String = "") -> LimitProvider {
        LimitProvider(
            provider: id,
            status: "ok",
            stale: false,
            planLabel: "",
            accountKey: account,
            windows: used.map { used in
                [
                    LimitWindow(label: "5h", kind: "session", usedPercent: used / 2),
                    LimitWindow(label: "Weekly", kind: "weekly", usedPercent: used),
                ]
            } ?? [LimitWindow(label: "Credits", kind: "credits", remaining: 5.0, metric: "credits")]
        )
    }

    private let claude = LimitLayoutTests.provider("claude", 30.0)
    private let codex = LimitLayoutTests.provider("codex", 80.0)
    private let deepseek = LimitLayoutTests.provider("deepseek", nil)
    private let gemini = LimitLayoutTests.provider("gemini", 50.0)
    private var all: [LimitProvider] { [deepseek, claude, codex, gemini] }

    private func ids(_ list: [LimitProvider]) -> [String] { list.map(\.provider) }

    @Test func defaultOrderIsLeastRemainingFirstWithUnmeteredLast() {
        #expect(ids(all.arranged(LimitLayout())) == ["codex", "gemini", "claude", "deepseek"])
    }

    @Test func hiddenProvidersAreLeftOutButStillListedForSettings() {
        let layout = LimitLayout().withVisible("codex", false)
        #expect(ids(all.arranged(layout)) == ["gemini", "claude", "deepseek"])
        #expect(ids(all.inLayoutOrder(layout)) == ["codex", "gemini", "claude", "deepseek"])
        #expect(layout.isHidden(codex))
        #expect(!layout.withVisible("codex", true).isHidden(codex))
    }

    @Test func movingPinsACustomOrderAndNewProvidersAppend() {
        let shown = all.inLayoutOrder(LimitLayout())
        let layout = LimitLayout().moved(shown, key: "claude", delta: -1)
        #expect(ids(all.arranged(layout)) == ["codex", "claude", "gemini", "deepseek"])
        // A provider that appears later goes after the pinned ones.
        let kimi = Self.provider("kimi", 99.0)
        #expect(ids((all + [kimi]).arranged(layout)) == ["codex", "claude", "gemini", "deepseek", "kimi"])
        #expect(ids(all.arranged(LimitLayout())) == ids(all.arranged(layout.withDefaultOrder())))
    }

    @Test func movingAtTheEdgeOrAnUnknownKeyChangesNothing() {
        let shown = all.inLayoutOrder(LimitLayout())
        #expect(LimitLayout().moved(shown, key: "codex", delta: -1) == LimitLayout())
        #expect(LimitLayout().moved(shown, key: "nope", delta: 1) == LimitLayout())
    }

    @Test func absentProvidersKeepTheirPlaceInTheStoredOrder() {
        let layout = LimitLayout(order: ["gemini", "claude", "codex"])
        let now = [claude, codex]
        let moved = layout.moved(now.inLayoutOrder(layout), key: "codex", delta: -1)
        #expect(moved.order == ["gemini", "codex", "claude"])
        // The same holds for a drag on Home.
        #expect(layout.reordered(now.inLayoutOrder(layout), ["codex", "claude"]).order == ["gemini", "codex", "claude"])
    }

    @Test func accountsOfOneProviderAreSeparate() {
        let personal = Self.provider("codex", 10.0, account: "sha256:aa")
        let team = Self.provider("codex", 90.0, account: "sha256:bb")
        let layout = LimitLayout().withVisible(personal.layoutKey(), false)
        #expect([personal, team].arranged(layout) == [team])
        #expect(personal.layoutKey() == "codex|sha256:aa")
    }

    @Test func encodingRoundTrips() {
        let layout = LimitLayout(hidden: ["codex|sha256:aa", "claude"], order: ["gemini", "claude"])
        let back = LimitLayout.decode(hidden: LimitLayout.encodeHidden(layout), order: LimitLayout.encodeOrder(layout))
        #expect(back == layout)
        #expect(LimitLayout.decode(hidden: nil, order: "") == LimitLayout())
    }

    private let antigravity = LimitProvider(
        provider: "antigravity", status: "ok", stale: false, planLabel: "Pro", accountKey: "sha256:cc",
        windows: [
            LimitWindow(label: "Gemini 5-hour", kind: "session", usedPercent: 10.0),
            LimitWindow(label: "Gemini weekly", kind: "weekly", usedPercent: 20.0),
            LimitWindow(label: "Claude/GPT 5-hour", kind: "session", usedPercent: 30.0),
            LimitWindow(label: "Claude/GPT weekly", kind: "weekly", usedPercent: 40.0),
            LimitWindow(label: "Daily", kind: "daily", usedPercent: 5.0),
        ]
    )
    private let monthlyOnly = LimitProvider(
        provider: "codex", status: "ok", stale: false, planLabel: "", accountKey: "",
        windows: [LimitWindow(label: "Monthly", kind: "billing", usedPercent: 12.0)]
    )

    private func labels(_ windows: [LimitWindow]) -> [String] { windows.map(\.label) }

    @Test func homeShowsSessionAndWeeklyByDefaultOrEverythingWithoutThem() {
        #expect(
            labels(LimitLayout().homeWindows(antigravity))
                == ["Gemini 5-hour", "Gemini weekly", "Claude/GPT 5-hour", "Claude/GPT weekly"]
        )
        #expect(labels(LimitLayout().homeWindows(monthlyOnly)) == ["Monthly"])
    }

    @Test func windowChoicesAreStoredAsExceptionsAndKeepHubOrder() {
        let gemini5h = antigravity.windows[0]
        let daily = antigravity.windows[4]
        let layout = LimitLayout()
            .withWindow(antigravity, gemini5h, visible: false)
            .withWindow(antigravity, daily, visible: true)
        #expect(
            labels(layout.homeWindows(antigravity))
                == ["Gemini weekly", "Claude/GPT 5-hour", "Claude/GPT weekly", "Daily"]
        )
        #expect(layout.windowsHidden.count == 1)
        #expect(layout.windowsShown.count == 1)
        // Going back to the default removes the exception instead of storing it.
        let back = layout.withWindow(antigravity, gemini5h, visible: true).withWindow(antigravity, daily, visible: false)
        #expect(back == LimitLayout())
    }

    @Test func windowChoicesRoundTripThroughEncoding() {
        let layout = LimitLayout().withWindow(antigravity, antigravity.windows[0], visible: false)
            .withWindow(antigravity, antigravity.windows[4], visible: true)
        let back = LimitLayout.decode(
            hidden: LimitLayout.encodeHidden(layout),
            order: LimitLayout.encodeOrder(layout),
            windowsShown: LimitLayout.encodeWindowsShown(layout),
            windowsHidden: LimitLayout.encodeWindowsHidden(layout)
        )
        #expect(back == layout)
        #expect(labels(back.homeWindows(antigravity)) == labels(layout.homeWindows(antigravity)))
    }

    @Test func draggingHomeCardsKeepsOtherProvidersInPlace() {
        // Display order: codex, gemini, claude, deepseek; gemini is not on Home.
        let layout = LimitLayout().withVisible("gemini", false)
        let shown = all.inLayoutOrder(layout)
        let dragged = layout.reordered(shown, ["claude", "codex", "deepseek"])
        #expect(ids(all.inLayoutOrder(dragged)) == ["claude", "gemini", "codex", "deepseek"])
        #expect(ids(all.arranged(dragged)) == ["claude", "codex", "deepseek"])
        // No change, or keys that are not all present, leave the layout alone.
        #expect(layout.reordered(shown, ["codex", "claude", "deepseek"]) == layout)
        #expect(layout.reordered(shown, ["claude", "nope"]) == layout)
    }

    @Test func separatorsInHubTextDoNotBreakStoredKeys() {
        let odd = LimitProvider(
            provider: "x", status: "ok", stale: false, planLabel: "", accountKey: "a\nb",
            windows: [LimitWindow(label: "five\nhour", kind: "daily", usedPercent: 1.0)]
        )
        let layout = LimitLayout().withWindow(odd, odd.windows[0], visible: false)
        let back = LimitLayout.decode(
            hidden: nil,
            order: nil,
            windowsShown: LimitLayout.encodeWindowsShown(layout),
            windowsHidden: LimitLayout.encodeWindowsHidden(layout)
        )
        #expect(back == layout)
        #expect(back.homeWindows(odd).isEmpty)
    }

    @Test func homeSnapshotKeepsOnlyChosenWindows() {
        let layout = LimitLayout().withWindow(antigravity, antigravity.windows[0], visible: false)
        let snapshot = StatsSnapshot(providers: [antigravity, monthlyOnly]).withLimitLayout(layout.withVisible("codex", false))
        #expect(snapshot.providers.map(\.provider) == ["antigravity"])
        #expect(snapshot.providers.first.map { labels($0.windows) } == ["Gemini weekly", "Claude/GPT 5-hour", "Claude/GPT weekly"])
    }
}
