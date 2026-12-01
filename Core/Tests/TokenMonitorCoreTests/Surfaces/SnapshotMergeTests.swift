import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../SnapshotMergeTest.kt, plus SnapshotJson round-trip tests.
@Suite struct SnapshotMergeTests {
    private let fixedToday = LocalDate(year: 2026, month: 5, day: 18)

    private func makePrevious() throws -> StatsSnapshot {
        try StatsParser.parse(
            """
            {
              "updatedAt": "2026-05-18T00:00:00.000Z",
              "periods": { "today": { "totalTokens": 50, "costUsd": 1 } },
              "limits": { "updatedAt": "2026-05-18T00:00:00.000Z", "providers": [] },
              "devices": [
                { "deviceId": "macbook", "hostname": "mac", "stale": false, "periods": { "today": { "totalTokens": 50 } } }
              ]
            }
            """,
            today: fixedToday
        )
    }

    @Test func unauthorizedDoesNotReplaceSnapshot() throws {
        let previous = try makePrevious()
        let outcome = HubResponses.classifyStatsResponse(status: 401, body: #"{"error":"unauthorized"}"#)
        #expect(outcome == .failure(.unauthorized))
        #expect(reduceSnapshot(previous, outcome) == previous)
    }

    @Test func secretRequiredAndHubStoppingAreDistinct() {
        #expect(
            HubResponses.classifyStatsResponse(status: 503, body: #"{"error":"secret_required"}"#)
                == .failure(.secretRequired)
        )
        #expect(
            HubResponses.classifyStatsResponse(status: 503, body: #"{"error":"hub_stopping"}"#)
                == .failure(.hubStopping)
        )
        #expect(HubResponses.classifyHealth(status: 503, body: #"{"error":"hub_stopping"}"#) == .hubStopping)
        #expect(HubResponses.classifyHealth(status: 200, body: #"{"ok":true}"#) == nil)
    }

    @Test func malformedJsonKeepsThePreviousSnapshot() throws {
        let previous = try makePrevious()
        let outcome = HubResponses.classifyStatsResponse(status: 200, body: "not-json")
        #expect(outcome == .failure(.malformed))
        let reduced = try #require(reduceSnapshot(previous, outcome))
        #expect(reduced.today.totalTokens == 50)
    }

    @Test func freshnessUpdatesTimestampsWithoutReplacingUsage() throws {
        let previous = try makePrevious()
        let outcome = HubResponses.classifySse(
            event: "freshness",
            data: """
            {
              "type": "freshness",
              "stats": {
                "updatedAt": "2026-05-18T01:00:00.000Z",
                "limits": { "updatedAt": "2026-05-18T01:00:00.000Z" },
                "devices": [
                  { "deviceId": "macbook", "stale": true, "ageMs": 900000, "receivedAt": "2026-05-18T00:45:00.000Z" }
                ]
              }
            }
            """
        )
        let unwrapped = try #require(outcome)
        let next = try #require(reduceSnapshot(previous, unwrapped))
        #expect(next.today.totalTokens == 50)
        #expect(next.today.costUsd == 1.0)
        try #require(next.devices.count == 1)
        #expect(next.devices[0].stale)
        #expect(next.devices[0].ageMs == 900_000)
        #expect(next.updatedAt == "2026-05-18T01:00:00.000Z")
        #expect(next.limitsUpdatedAt == "2026-05-18T01:00:00.000Z")
        #expect(next.providers.isEmpty)
    }

    @Test func freshnessWithoutASnapshotStaysEmpty() throws {
        let outcome = HubResponses.classifySse(
            event: "freshness",
            data: #"{"stats":{"updatedAt":"2026-05-18T01:00:00.000Z"}}"#
        )
        let unwrapped = try #require(outcome)
        #expect(reduceSnapshot(nil, unwrapped) == nil)
    }

    @Test func statsEventReplacesTheSnapshot() throws {
        let previous = try makePrevious()
        let outcome = HubResponses.classifySse(
            event: "stats",
            data: #"{"type":"stats","stats":{"periods":{"today":{"totalTokens":9}}}}"#
        )
        let unwrapped = try #require(outcome)
        let next = try #require(reduceSnapshot(previous, unwrapped))
        #expect(next.today.totalTokens == 9)
    }

    // MARK: SnapshotJson (not in the Android tests)

    @Test func snapshotJsonRoundTripsPopulatedSnapshot() throws {
        let snapshot = StatsSnapshot(
            updatedAt: "2026-05-18T01:00:00.000Z",
            staleAfterMs: 600_000,
            today: PeriodSummary(
                totalTokens: 1_234_567,
                costUsd: 1.25,
                clients: [ClientUsage(id: "codex", tokens: 400_000, costUsd: 0.4)],
                models: [
                    ClientUsage(id: "gpt-5.5", tokens: 1_000_000, costUsd: 1.0),
                    ClientUsage(id: unattributedId, tokens: 234_567, costUsd: 0.25),
                ],
                toolModels: [
                    ToolModelUsage(toolId: "codex", models: [ClientUsage(id: "gpt-5.5", tokens: 400_000, costUsd: 0.0)])
                ]
            ),
            month: PeriodSummary(totalTokens: 9_000_000, costUsd: 12.5),
            allTime: PeriodSummary(totalTokens: 42_000_000_000, costUsd: 80.125),
            providers: [
                LimitProvider(
                    provider: "deepseek",
                    status: "ok",
                    stale: false,
                    planLabel: "API \"Pro\"\n/v1",
                    accountKey: "sha256:abc",
                    windows: [
                        LimitWindow(
                            label: "Balance",
                            kind: "credits",
                            usedPercent: nil,
                            remaining: 12.5,
                            currency: "CNY",
                            metric: "credits",
                            resetsAt: nil,
                            showMeter: false
                        ),
                        LimitWindow(
                            label: "5h",
                            kind: "session",
                            usedPercent: 42.5,
                            resetsAt: "2026-05-18T21:00:00.000Z",
                            showMeter: true
                        ),
                    ]
                )
            ],
            limitsUpdatedAt: "2026-05-18T00:59:00.000Z",
            devices: [
                DeviceSummary(
                    deviceId: "macbook",
                    hostname: "macbook.local",
                    stale: true,
                    ageMs: 28_000,
                    todayTokens: 100,
                    monthTokens: 400,
                    allTimeTokens: 900,
                    updatedAt: "2026-05-18T00:59:32.000Z",
                    receivedAt: "2026-05-18T00:59:33.000Z"
                )
            ],
            week: [DayUsage(date: "2026-05-17", tokens: nil, costUsd: nil), DayUsage(date: "2026-05-18", tokens: 50, costUsd: 0.5)],
            daily: [DayUsage(date: "2026-05-18", tokens: 50, costUsd: 0.5)],
            monthly: [MonthUsage(month: "2026-05", tokens: 900, costUsd: 12.0)],
            history: HistorySummary(
                totalTokens: 5_000,
                costUsd: 20.0,
                activeDays: 12,
                currentStreak: 3,
                peakDayTokens: 800,
                favoriteModel: "gpt-5.5",
                messages: 40,
                activeTimeMs: 5_400_000
            ),
            historyRevision: "rev-1",
            historyDaily: [DayUsage(date: "2025-11-02", tokens: 10, costUsd: 1.0)]
        )
        let encoded = SnapshotJson.encode(snapshot)
        #expect(SnapshotJson.decode(encoded) == snapshot)
    }

    @Test func snapshotJsonEncodesDefaultsAndIgnoresUnknownKeys() throws {
        let encoded = SnapshotJson.encode(StatsSnapshot())
        guard case .object(let root) = try JSONValue.parse(encoded) else {
            Issue.record("expected JSON object")
            return
        }
        #expect(root.keys == [
            "updatedAt", "staleAfterMs", "today", "month", "allTime",
            "providers", "limitsUpdatedAt", "devices", "week", "daily",
            "monthly", "history", "historyRevision", "historyDaily",
        ])
        #expect(root["staleAfterMs"] == .null)
        #expect(root["limitsUpdatedAt"] == .null)
        #expect(root["history"] == .null)
        #expect(SnapshotJson.decode(encoded) == StatsSnapshot())

        let withUnknown = #"{"extraField":123,"updatedAt":"2026-05-18T00:00:00Z","providers":[{"provider":"codex","status":"ok","stale":false,"planLabel":"Plus","unknown":true,"windows":[{"label":"5h","kind":"session"}]}]}"#
        let decoded = try #require(SnapshotJson.decode(withUnknown))
        #expect(decoded.updatedAt == "2026-05-18T00:00:00Z")
        try #require(decoded.providers.count == 1)
        #expect(decoded.providers[0].accountKey == "")
        try #require(decoded.providers[0].windows.count == 1)
        #expect(decoded.providers[0].windows[0].showMeter)
    }

    @Test func snapshotJsonDecodesGarbageAndWrongTypesAsNil() {
        #expect(SnapshotJson.decode("") == nil)
        #expect(SnapshotJson.decode("not-json") == nil)
        #expect(SnapshotJson.decode("[]") == nil)
        #expect(SnapshotJson.decode("null") == nil)
        #expect(SnapshotJson.decode(#"{"today":null}"#) == nil)
        #expect(SnapshotJson.decode(#"{"today":{"totalTokens":"50"}}"#) == nil)
        #expect(SnapshotJson.decode(#"{"today":{"totalTokens":1.5}}"#) == nil)
        #expect(SnapshotJson.decode(#"{"today":{"clients":[{"tokens":1,"costUsd":0}]}}"#) == nil)
        #expect(SnapshotJson.decode(#"{"providers":[{"provider":"x","status":"ok","stale":"false","planLabel":""}]}"#) == nil)
        #expect(SnapshotJson.decode(#"{"history":{"activeDays":999999999999}}"#) == nil)
    }
}
