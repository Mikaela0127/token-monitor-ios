import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../IslandPayloadTest.kt, plus exact kotlinx formatting checks.
@Suite struct IslandPayloadTests {
    private let fixedToday = LocalDate(year: 2026, month: 5, day: 18)

    @Test func protocol3CarriesTheIslandAndProtocol2CarriesTicker() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "periods": { "today": { "totalTokens": 1200000, "costUsd": 1.2 } },
              "limits": {
                "providers": [
                  {
                    "provider": "codex",
                    "windows": [
                      { "label": "Weekly", "usedPercent": 20 },
                      { "label": "5h", "usedPercent": 82.4 }
                    ]
                  }
                ]
              }
            }
            """,
            today: fixedToday
        )

        #expect(IslandPayload.json(snapshot, focusProtocol: 1) == nil)
        #expect(IslandPayload.json(snapshot, focusProtocol: 0) == nil)

        let island = try param(try #require(IslandPayload.json(snapshot, focusProtocol: 3)))
        #expect(island["ticker"] == nil)
        #expect(island["business"] == .string("token_usage"))
        #expect(island["updatable"] == .literal("true"))
        #expect(island["enableFloat"] == .literal("false"))
        #expect(island["islandFirstFloat"] == .literal("false"))
        #expect(island["filterWhenNoPermission"] == .literal("false"))
        #expect(island["reopen"] == .string("reopen"))
        #expect(island["aodTitle"] == .string("1.2M"))
        let paramIsland = try #require(island.child("param_island"))
        let textInfo = try #require(
            paramIsland.child("bigIslandArea")?.child("imageTextInfoLeft")?.child("textInfo")
        )
        #expect(textInfo["title"] == .string("1.2M"))
        let smallPicInfo = try #require(paramIsland.child("smallIslandArea")?.child("picInfo"))
        #expect(smallPicInfo["type"] == .literal("1"))
        let progressInfo = try #require(island.child("progressInfo"))
        #expect(progressInfo["progress"] == .literal("82"))
        #expect(!progressInfo.keys.contains { $0.hasPrefix("pic") })
        let base = try #require(island.child("baseInfo"))
        #expect(base["type"] == .literal("2"))
        #expect(base["title"] == .string("codex 5h"))
        #expect(base["content"] == .string("82%"))

        let focus = try param(try #require(IslandPayload.json(snapshot, focusProtocol: 2)))
        #expect(focus["ticker"] == .string("1.2M"))
        #expect(focus["param_island"] == nil)
        let focusProgress = try #require(focus.child("progressInfo"))
        #expect(focusProgress["progress"] == .literal("82"))
    }

    @Test func withoutAPercentTheExpandedCardShowsTokensAndCost() throws {
        let snapshot = try StatsParser.parse(
            #"{"periods":{"today":{"totalTokens":1200000,"costUsd":1.2}}}"#,
            today: fixedToday
        )
        let island = try param(try #require(IslandPayload.json(snapshot, focusProtocol: 3)))
        #expect(island["progressInfo"] == nil)
        let base = try #require(island.child("baseInfo"))
        #expect(base["type"] == .literal("1"))
        #expect(base["title"] == .string("1.2M"))
        #expect(base["content"] == .string("$1.2000"))
    }

    // MARK: Exact kotlinx formatting and edge cases (not in the Android tests)

    @Test func exactJsonKeyOrderAndEscaping() throws {
        let snapshot = StatsSnapshot(
            today: PeriodSummary(totalTokens: 1_200_000, costUsd: 1.2),
            providers: [
                LimitProvider(
                    provider: "a/b\"c\\d",
                    status: "ok",
                    stale: false,
                    planLabel: "",
                    windows: [LimitWindow(label: "line\n\u{0}end", kind: "5h", usedPercent: 82.5)]
                )
            ]
        )
        let raw = try #require(IslandPayload.json(snapshot, focusProtocol: 2))
        let expected = ##"{"param_v2":{"protocol":1,"business":"token_usage","updatable":true,"reopen":"reopen","islandFirstFloat":false,"enableFloat":false,"filterWhenNoPermission":false,"aodTitle":"1.2M","ticker":"1.2M","baseInfo":{"type":2,"title":"a/b\"c\\d line\n\u0000end","content":"83%","colorTitle":"#22C55E"},"progressInfo":{"progress":83,"colorProgress":"#22C55E","colorProgressEnd":"#22C55E"}}}"##
        #expect(raw == expected)
    }

    @Test func roundingUsesKotlinHalfUpAndClampsProgressOnly() throws {
        let snapshot = StatsSnapshot(
            today: PeriodSummary(totalTokens: 500, costUsd: 0.5),
            providers: [
                LimitProvider(
                    provider: String(repeating: "x", count: 35),
                    status: "ok",
                    stale: false,
                    planLabel: "",
                    windows: [LimitWindow(label: "1234567890", kind: "5h", usedPercent: 120.5)]
                )
            ]
        )
        let island = try param(try #require(IslandPayload.json(snapshot, focusProtocol: 3)))
        let base = try #require(island.child("baseInfo"))
        #expect(base["title"] == .string(String(repeating: "x", count: 35) + " 1234"))
        #expect(base["content"] == .string("121%"))
        let progress = try #require(island.child("progressInfo"))
        #expect(progress["progress"] == .literal("100"))
    }

    private func param(_ payload: String) throws -> JSONObject {
        guard case .object(let root) = try JSONValue.parse(payload),
              let paramV2 = root.child("param_v2") else {
            Issue.record("expected param_v2 object in \(payload)")
            throw StatsParseError.unexpectedShape("param_v2")
        }
        return paramV2
    }
}
