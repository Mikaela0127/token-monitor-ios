import Foundation
import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../StatsParserTest.kt.
@Suite struct StatsParserTests {
    private func close(_ actual: Double?, _ expected: Double, _ tolerance: Double = 0.0001) -> Bool {
        guard let actual else { return false }
        return abs(actual - expected) <= tolerance
    }

    @Test func parsesPeriodsClientsAndLimits() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "updatedAt": "2026-05-18T18:02:19.459Z",
              "staleAfterMs": 600000,
              "periods": {
                "today": {
                  "totalTokens": 1234567,
                  "costUsd": 1.25,
                  "clients": { "codex": 400000, "claude": 834567 },
                  "clientCosts": { "codex": 0.4, "claude": 0.85 }
                },
                "month": { "totalTokens": 9000000, "costUsd": 12.5 },
                "allTime": { "totalTokens": 42000000000, "costUsd": 80 }
              },
              "limits": {
                "updatedAt": "2026-05-18T18:00:00.000Z",
                "providers": [
                  {
                    "provider": "codex",
                    "accountKey": "sha256:abc",
                    "status": "ok",
                    "stale": false,
                    "planLabel": "Plus",
                    "windows": [
                      { "kind": "session", "label": "5h", "usedPercent": 42, "resetsAt": "2026-05-18T21:00:00.000Z" },
                      { "kind": "weekly", "usedPercent": 20, "showMeter": true }
                    ]
                  }
                ]
              },
              "devices": [
                {
                  "deviceId": "macbook",
                  "hostname": "macbook.local",
                  "stale": false,
                  "ageMs": 28000,
                  "periods": { "today": { "totalTokens": 100 } }
                }
              ]
            }
            """
        )

        #expect(snapshot.today.totalTokens == 1_234_567)
        #expect(close(snapshot.today.costUsd, 1.25))
        #expect(snapshot.today.clients.map(\.id) == ["claude", "codex"])
        #expect(snapshot.today.clients[0].tokens == 834_567)
        #expect(close(snapshot.today.clients[0].costUsd, 0.85))
        #expect(snapshot.month.totalTokens == 9_000_000)
        #expect(close(snapshot.month.costUsd, 12.5))
        #expect(snapshot.allTime.totalTokens == 42_000_000_000)
        try #require(snapshot.providers.count == 1)
        let provider = snapshot.providers[0]
        #expect(provider.planLabel == "Plus")
        #expect(provider.accountKey == "sha256:abc")
        #expect(close(provider.windows[0].usedPercent, 42.0, 0.001))
        #expect(provider.windows[0].label == "5h")
        #expect(provider.windows[1].label == "weekly")
        try #require(snapshot.devices.count == 1)
        #expect(snapshot.devices[0].hostname == "macbook.local")
        #expect(snapshot.devices[0].todayTokens == 100)
        #expect(!snapshot.anyDeviceStale)
    }

    @Test func creditsWithoutPercentStayUnmetered() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "limits": {
                "providers": [
                  {
                    "provider": "deepseek",
                    "accountLabel": "API",
                    "windows": [
                      { "metric": "credits", "label": "Balance", "remaining": 12.5, "currency": "CNY", "showMeter": false }
                    ]
                  }
                ]
              }
            }
            """
        )
        try #require(snapshot.providers.count == 1)
        try #require(snapshot.providers[0].windows.count == 1)
        let window = snapshot.providers[0].windows[0]
        #expect(snapshot.providers[0].planLabel == "API")
        #expect(window.usedPercent == nil)
        #expect(close(window.remaining, 12.5, 0.001))
        #expect(window.currency == "CNY")
        #expect(window.metric == "credits")
        #expect(!window.showMeter)
        #expect(snapshot.meteredWindows().isEmpty)
    }

    @Test func missingFieldsOnOlderPayloadsStayEmpty() throws {
        let snapshot = try StatsParser.parse(#"{"periods":{"today":{"totalTokens":10}}}"#)
        #expect(snapshot.today.totalTokens == 10)
        #expect(snapshot.today.costUsd == 0.0)
        #expect(snapshot.month.totalTokens == 0)
        #expect(snapshot.allTime.totalTokens == 0)
        #expect(snapshot.devices.isEmpty)
        #expect(snapshot.providers.isEmpty)
        #expect(snapshot.today.models.isEmpty)
        #expect(snapshot.week.isEmpty)
    }

    @Test func modelsKeepWireIdsAndAppendTheTokenGap() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "periods": {
                "today": {
                  "totalTokens": 100,
                  "costUsd": 1.5,
                  "models": { "gpt-5.5": 60, "claude-opus": 10 },
                  "modelCosts": { "gpt-5.5": 0.9, "claude-opus": 0.2 }
                }
              }
            }
            """
        )
        let models = snapshot.today.models
        #expect(models.map(\.id) == ["gpt-5.5", unattributedId, "claude-opus"])
        #expect(models[0].tokens == 60)
        #expect(close(models[0].costUsd, 0.9))
        #expect(models[1].tokens == 30)
        #expect(close(models[1].costUsd, 0.4))
        #expect(models[2].tokens == 10)
    }

    @Test func clientModelsBecomeToolModelGroups() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "periods": {
                "today": {
                  "totalTokens": 100,
                  "clientModels": {
                    "codex": { "gpt-5.5": 70, "gpt-5": 0 },
                    "claude": { "claude-opus": 30 }
                  }
                }
              }
            }
            """
        )
        let groups = snapshot.today.toolModels
        #expect(groups.map(\.toolId) == ["codex", "claude"])
        #expect(groups[0].models.map(\.id) == ["gpt-5.5"])
        #expect(groups[0].models.map(\.tokens) == [70])
        #expect(groups[1].models.map(\.tokens) == [30])
    }

    @Test func completeModelMapDoesNotInventUnattributed() throws {
        let snapshot = try StatsParser.parse(#"{"periods":{"today":{"totalTokens":100,"models":{"gpt-5.5":100}}}}"#)
        #expect(snapshot.today.models.map(\.id) == ["gpt-5.5"])
    }

    @Test func missingModelsStayEmptyEvenWhenThePeriodHasTokens() throws {
        let snapshot = try StatsParser.parse(#"{"periods":{"today":{"totalTokens":100}}}"#)
        #expect(snapshot.today.models.isEmpty)
    }

    @Test func devicePeriodsAndWeekAlignToTheSuppliedDay() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "periods": { "today": { "totalTokens": 80 } },
              "historyPreview": {
                "daily": [
                  { "date": "2026-05-12", "tokens": 5 },
                  { "date": "2026-05-16", "tokens": 100 },
                  { "date": "2026-05-18", "tokens": 1 },
                  { "date": "2026-05-01", "tokens": 999 },
                  { "date": "not-a-day", "tokens": 4 }
                ]
              },
              "devices": [
                {
                  "deviceId": "macbook",
                  "hostname": "",
                  "periods": {
                    "today": { "totalTokens": 80, "sessions": { "a": { "totalTokens": 80 } } },
                    "month": { "totalTokens": 400 },
                    "allTime": { "totalTokens": 900 }
                  }
                }
              ]
            }
            """,
            today: LocalDate(year: 2026, month: 5, day: 18)
        )
        try #require(snapshot.devices.count == 1)
        let device = snapshot.devices[0]
        #expect(device.hostname == "macbook")
        #expect(device.tokens(.today) == 80)
        #expect(device.tokens(.month) == 400)
        #expect(device.tokens(.allTime) == 900)
        #expect(
            snapshot.week.map(\.date)
                == ["2026-05-12", "2026-05-13", "2026-05-14", "2026-05-15", "2026-05-16", "2026-05-17", "2026-05-18"]
        )
        #expect(snapshot.week.map(\.tokens) == [5, nil, nil, nil, 100, nil, 80])
    }

    @Test func historyPreviewFeedsOverviewAndTrends() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "periods": { "today": { "totalTokens": 80, "costUsd": 1.5 } },
              "historyPreview": {
                "daily": [
                  { "date": "2026-05-16", "tokens": 100, "cost": 2.5 },
                  { "date": "2026-05-18", "tokens": 1, "cost": 0.1 }
                ],
                "monthly": [
                  { "month": "2026-05", "tokens": 900, "cost": 12 },
                  { "month": "2026-04", "tokens": 100, "cost": 1 }
                ],
                "summary": {
                  "totalTokens": 5000,
                  "totalCost": 20,
                  "activeDays": 12,
                  "currentStreak": 3,
                  "peakDayTokens": 800,
                  "favoriteModel": "gpt-5.5",
                  "messages": 40,
                  "activeTimeMs": 5400000
                }
              }
            }
            """,
            today: LocalDate(year: 2026, month: 5, day: 18)
        )
        #expect(snapshot.daily.count == 30)
        #expect(snapshot.daily.last?.tokens == 80)
        #expect(close(snapshot.daily.last?.costUsd, 1.5))
        #expect(snapshot.daily.first { $0.date == "2026-05-16" }?.tokens == 100)
        let may15 = try #require(snapshot.daily.first { $0.date == "2026-05-15" })
        #expect(may15.tokens == nil)
        #expect(snapshot.monthly.count == 12)
        #expect(snapshot.monthly.last?.tokens == 900)
        #expect(snapshot.monthly.first { $0.month == "2026-04" }?.tokens == 100)
        let summary = try #require(snapshot.history)
        #expect(summary.totalTokens == 5000)
        #expect(close(summary.costUsd, 20.0))
        #expect(summary.activeDays == 12)
        #expect(summary.currentStreak == 3)
        #expect(summary.peakDayTokens == 800)
        #expect(summary.favoriteModel == "gpt-5.5")
        #expect(summary.messages == 40)
        #expect(summary.activeTimeMs == 5_400_000)
    }

    @Test func historyPayloadKeepsEveryDayAndStatsKeepTheRevision() throws {
        let snapshot = try StatsParser.parse(
            #"{"historyRevision":"rev-1","periods":{"today":{"totalTokens":1}}}"#,
            today: LocalDate(year: 2026, month: 10, day: 31)
        )
        #expect(snapshot.historyRevision == "rev-1")
        let days = try StatsParser.parseHistoryDays(
            """
            {
              "daily": [
                { "date": "2026-10-31T00:00:00.000Z", "tokens": 20, "cost": 2 },
                { "date": "not-a-day", "tokens": 9 },
                { "date": "2025-11-02", "tokens": 10, "cost": 1 }
              ],
              "monthly": [{ "month": "2024-01", "tokens": 999 }]
            }
            """
        )
        #expect(days.map(\.date) == ["2025-11-02", "2026-10-31"])
        #expect(days.first?.tokens == 10)
        #expect(close(days.first?.costUsd, 1.0))
    }

    @Test func laterStatsKeepTheDailyArchiveAndPatchToday() throws {
        let previous = StatsSnapshot(
            historyRevision: "old",
            historyDaily: [DayUsage(date: "2026-10-30", tokens: 1, costUsd: 0), DayUsage(date: "2026-10-31", tokens: 2, costUsd: 0)]
        )
        let next = StatsSnapshot(
            daily: [DayUsage(date: "2026-10-31", tokens: 9, costUsd: 1.0)],
            historyRevision: "new"
        )
        let reduced = try #require(reduceSnapshot(previous, .stats(next)))
        #expect(reduced.historyRevision == "new")
        let oct30 = reduced.historyDaily.filter { $0.date == "2026-10-30" }
        let oct31 = reduced.historyDaily.filter { $0.date == "2026-10-31" }
        try #require(oct30.count == 1 && oct31.count == 1)
        #expect(oct30[0].tokens == 1)
        #expect(oct31[0].tokens == 9)
        #expect(close(oct31[0].costUsd, 1.0))
    }

    @Test func nullHistoryPreviewLeavesTheWeekEmpty() throws {
        let snapshot = try StatsParser.parse(#"{"historyPreview":null,"periods":{"today":{"totalTokens":10}}}"#)
        #expect(snapshot.week.isEmpty)
    }

    @Test func showMeterFalseIsExcludedFromMeteredWindows() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "limits": {
                "providers": [
                  {
                    "provider": "claude",
                    "windows": [
                      { "label": "Hidden", "usedPercent": 90, "showMeter": false },
                      { "label": "Weekly", "usedPercent": 15 }
                    ]
                  }
                ]
              }
            }
            """
        )
        let metered = snapshot.meteredWindows()
        #expect(metered.count == 1)
        #expect(metered.first?.label == "Weekly")
        #expect(close(metered.first?.usedPercent, 15.0, 0.001))
    }
}
