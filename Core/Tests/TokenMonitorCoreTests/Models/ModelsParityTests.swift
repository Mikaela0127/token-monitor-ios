import Testing
@testable import TokenMonitorCore

/// Behaviour the Android core has without a dedicated Android test: tolerant JSON reading,
/// hub response classification, freshness events and calendar arithmetic.
@Suite struct ModelsParityTests {
    @Test func wrongTypedFieldsFallBackLikeKotlinx() throws {
        let snapshot = try StatsParser.parse(
            """
            {
              "updatedAt": 1.50,
              "staleAfterMs": "600000",
              "historyRevision": null,
              "periods": {
                "today": { "totalTokens": "12", "costUsd": true },
                "month": { "totalTokens": 12.9 },
                "allTime": { "totalTokens": -3.7e2 }
              },
              "limits": {
                "updatedAt": null,
                "providers": [
                  { "provider": "" },
                  7,
                  { "provider": "a", "stale": "true", "status": " ", "windows": [{ "kind": "weekly", "showMeter": "false", "usedPercent": "5" }] }
                ]
              },
              "devices": [{ "deviceId": "d", "stale": 1, "ageMs": 2.9, "updatedAt": "" }, { "hostname": "x" }]
            }
            """
        )
        // kotlinx keeps a number's literal text and reads JSON null as the text "null".
        #expect(snapshot.updatedAt == "1.50")
        #expect(snapshot.historyRevision == "null")
        #expect(snapshot.limitsUpdatedAt == "null")
        #expect(snapshot.staleAfterMs == nil)
        #expect(snapshot.today.totalTokens == 0)
        #expect(snapshot.today.costUsd == 0)
        #expect(snapshot.month.totalTokens == 12)
        #expect(snapshot.allTime.totalTokens == -370)
        try #require(snapshot.providers.count == 1)
        let provider = snapshot.providers[0]
        #expect(provider.stale)
        #expect(provider.status == "ok")
        #expect(provider.windows.first?.showMeter == false)
        #expect(provider.windows.first?.usedPercent == nil)
        try #require(snapshot.devices.count == 1)
        #expect(snapshot.devices[0].hostname == "d")
        #expect(!snapshot.devices[0].stale)
        #expect(snapshot.devices[0].ageMs == 2)
        #expect(snapshot.devices[0].updatedAt == nil)
    }

    @Test func hugeAndNonFiniteNumbersSaturateOrDropLikeKotlin() throws {
        let snapshot = try StatsParser.parse(
            #"{"periods":{"today":{"totalTokens":1e400,"costUsd":1e400},"month":{"totalTokens":99999999999999999999},"allTime":{"totalTokens":9007199254740993}}}"#
        )
        #expect(snapshot.today.totalTokens == 0)
        #expect(snapshot.today.costUsd == 0)
        #expect(snapshot.month.totalTokens == Int.max)
        #expect(snapshot.allTime.totalTokens == 9_007_199_254_740_993)
    }

    @Test func duplicateKeysTakeTheLastValue() throws {
        let snapshot = try StatsParser.parse(#"{"periods":{"today":{"totalTokens":1,"totalTokens":2}}}"#)
        #expect(snapshot.today.totalTokens == 2)
    }

    @Test func invalidBodiesThrow() {
        #expect(throws: StatsParseError.invalidJSON) { try StatsParser.parse("{") }
        #expect(throws: StatsParseError.invalidJSON) { try StatsParser.parse("[1,]") }
        #expect(throws: StatsParseError.invalidJSON) { try StatsParser.parse("{} x") }
        #expect(throws: StatsParseError.unexpectedShape("stats root")) { try StatsParser.parse("[]") }
        #expect(throws: StatsParseError.unexpectedShape("history")) { try StatsParser.parseHistoryDays(#"{"daily":{}}"#) }
        let deep = String(repeating: "[", count: 600) + String(repeating: "]", count: 600)
        #expect(throws: StatsParseError.invalidJSON) { try StatsParser.parse(deep) }
    }

    @Test func stringEscapesDecode() throws {
        let snapshot = try StatsParser.parse(#"{"updatedAt":"a\"b\\c\/é😀\n"}"#)
        #expect(snapshot.updatedAt == "a\"b\\c/é😀\n")
    }

    @Test func modelGapCostIsNeverNegativeAndToolModelsSkipBlanks() throws {
        let snapshot = try StatsParser.parse(
            """
            {"periods":{"today":{"totalTokens":50,"costUsd":0.1,
              "models":{"m":10," ":5},"modelCosts":{"m":0.5,"extra":0.1},
              "clientModels":{" ":{"x":1},"t":{"":3,"a":2.9,"b":"4"},"u":{}}}}}
            """
        )
        let models = snapshot.today.models
        #expect(models.map(\.id) == [unattributedId, "m", "extra"])
        #expect(models[0].tokens == 40)
        #expect(models[0].costUsd == 0)
        #expect(models[2].tokens == 0)
        #expect(snapshot.today.toolModels == [ToolModelUsage(toolId: "t", models: [ClientUsage(id: "a", tokens: 2, costUsd: 0)])])
    }

    @Test func monthlySpansTheYearBoundary() throws {
        let snapshot = try StatsParser.parse(#"{"historyPreview":{}}"#, today: LocalDate(year: 2026, month: 2, day: 3))
        #expect(snapshot.monthly.first?.month == "2025-03")
        #expect(snapshot.monthly.last?.month == "2026-02")
        #expect(snapshot.week.first?.date == "2026-01-28")
        #expect(snapshot.daily.first?.date == "2026-01-05")
        #expect(snapshot.history == nil)
    }

    @Test func localDateArithmeticAndFormatting() {
        #expect(LocalDate(year: 2024, month: 3, day: 1).minusDays(1).description == "2024-02-29")
        #expect(LocalDate(year: 1970, month: 1, day: 1).epochDay == 0)
        #expect(LocalDate(epochDay: -1).description == "1969-12-31")
        #expect(LocalDate(year: 5, month: 1, day: 9).description == "0005-01-09")
        #expect(LocalDate(year: 12345, month: 1, day: 1).description == "+12345-01-01")
        #expect(LocalDate(year: 2026, month: 1, day: 31).yearMonthKey(minusMonths: 1) == "2025-12")
    }

    @Test func errorCodesAndHealth() {
        #expect(HubResponses.errorCode(#"{"error":"hub_stopping"}"#) == "hub_stopping")
        #expect(HubResponses.errorCode(#"{"error":503}"#) == "503")
        #expect(HubResponses.errorCode(#"{"error":null}"#) == nil)
        #expect(HubResponses.errorCode(#"{"error":{}}"#) == nil)
        #expect(HubResponses.errorCode("oops") == nil)
        #expect(HubResponses.classifyHealth(status: 204, body: "") == nil)
        #expect(HubResponses.classifyHealth(status: 503, body: #"{"error":"hub_stopping"}"#) == .hubStopping)
        #expect(HubResponses.classifyHealth(status: 503, body: "") == .unreachable)
    }

    @Test func statsResponsesClassify() {
        #expect(HubResponses.classifyStatsResponse(status: 401, body: "{}") == .failure(.unauthorized))
        #expect(HubResponses.classifyStatsResponse(status: 503, body: #"{"error":"secret_required"}"#) == .failure(.secretRequired))
        #expect(HubResponses.classifyStatsResponse(status: 503, body: #"{"error":"hub_stopping"}"#) == .failure(.hubStopping))
        #expect(HubResponses.classifyStatsResponse(status: 503, body: "") == .failure(.unreachable))
        #expect(HubResponses.classifyStatsResponse(status: 500, body: "{}") == .failure(.unreachable))
        #expect(HubResponses.classifyStatsResponse(status: 200, body: "[]") == .failure(.malformed))
        guard case .stats(let snapshot) = HubResponses.classifyStatsResponse(status: 200, body: #"{"updatedAt":"u"}"#) else {
            Issue.record("expected stats")
            return
        }
        #expect(snapshot.updatedAt == "u")
    }

    @Test func sseEventsClassify() {
        #expect(HubResponses.classifySse(event: "message", data: "{}") == nil)
        #expect(HubResponses.classifySse(event: "stats", data: "nope") == .failure(.malformed))
        #expect(HubResponses.classifySse(event: "stats", data: "{}") == .failure(.malformed))
        #expect(HubResponses.classifySse(event: "stats", data: #"{"stats":null}"#) == .failure(.malformed))
        #expect(HubResponses.classifySse(event: "freshness", data: #"{"stats":[]}"#) == .failure(.malformed))
        let outcome = HubResponses.classifySse(
            event: "freshness",
            data: #"{"stats":{"updatedAt":"t2","staleAfterMs":5.5,"limits":{"updatedAt":"l2"},"devices":[{"deviceId":"a","ageMs":9,"stale":true},{"deviceId":""},3]}}"#
        )
        let expected = FreshnessUpdate(
            updatedAt: "t2",
            staleAfterMs: 5,
            limitsUpdatedAt: "l2",
            devices: [DeviceFreshness(deviceId: "a", ageMs: 9, stale: true)]
        )
        #expect(outcome == .freshness(expected))
    }

    @Test func freshnessPatchesOnlyWhatItCarries() {
        let previous = StatsSnapshot(
            updatedAt: "t1",
            staleAfterMs: 100,
            limitsUpdatedAt: "l1",
            devices: [
                DeviceSummary(deviceId: "a", hostname: "A", stale: false, ageMs: 1, updatedAt: "u1", receivedAt: "r1"),
                DeviceSummary(deviceId: "b", hostname: "B", stale: false, ageMs: 2),
            ]
        )
        let update = FreshnessUpdate(updatedAt: "t2", devices: [DeviceFreshness(deviceId: "a", ageMs: 9, stale: true)])
        let reduced = reduceSnapshot(previous, .freshness(update))
        #expect(reduced?.updatedAt == "t2")
        #expect(reduced?.staleAfterMs == 100)
        #expect(reduced?.limitsUpdatedAt == "l1")
        #expect(reduced?.devices[0] == DeviceSummary(deviceId: "a", hostname: "A", stale: true, ageMs: 9, updatedAt: "u1", receivedAt: "r1"))
        #expect(reduced?.devices[1] == previous.devices[1])
        #expect(reduced?.anyDeviceStale == true)
        #expect(reduceSnapshot(nil, .freshness(update)) == nil)
        #expect(reduceSnapshot(previous, .failure(.unreachable)) == previous)
    }

    @Test func liveTodayIsAppendedWhenTheArchiveLacksIt() {
        let archive = [DayUsage(date: "2026-10-30", tokens: 1, costUsd: 0)]
        let appended = archive.overlayLiveToday([DayUsage(date: "2026-10-31T00:00:00Z", tokens: 5, costUsd: 0.5)])
        #expect(appended.map(\.tokens) == [1, 5])
        #expect(archive.overlayLiveToday([DayUsage(date: "bad", tokens: 5)]) == archive)
        #expect(archive.overlayLiveToday([]) == archive)
    }

    @Test func meteredWindowsSortHighestFirstAndKeepTiesInOrder() {
        let snapshot = StatsSnapshot(providers: [
            LimitProvider(provider: "p", status: "ok", stale: false, planLabel: "", windows: [
                LimitWindow(label: "", kind: "a", usedPercent: 10),
                LimitWindow(label: "b", kind: "b", usedPercent: 50),
                LimitWindow(label: "c", kind: "c", usedPercent: 10),
                LimitWindow(label: "d", kind: "d", usedPercent: -1),
                LimitWindow(label: "e", kind: "e", usedPercent: .infinity),
            ]),
        ])
        #expect(snapshot.meteredWindows().map(\.label) == ["b", "a", "c"])
    }

    @Test func doubleOrderingFollowsKotlinCompareTo() {
        // Kotlin sorts by Double.compareTo, which puts 0.0 above -0.0.
        let snapshot = StatsSnapshot(providers: [
            LimitProvider(provider: "p", status: "ok", stale: false, planLabel: "", windows: [
                LimitWindow(label: "neg", kind: "a", usedPercent: -0.0),
                LimitWindow(label: "pos", kind: "b", usedPercent: 0.0),
            ]),
        ])
        #expect(snapshot.meteredWindows().map(\.label) == ["pos", "neg"])
        let providers = [
            LimitProvider(provider: "neg", status: "ok", stale: false, planLabel: "", windows: [LimitWindow(label: "", kind: "session", usedPercent: -0.0)]),
            LimitProvider(provider: "pos", status: "ok", stale: false, planLabel: "", windows: [LimitWindow(label: "", kind: "session", usedPercent: 0.0)]),
        ]
        #expect(providers.inLayoutOrder(LimitLayout()).map(\.provider) == ["pos", "neg"])
        // Kotlin `maxOrNull` uses Math.max, so a provider with both zeros peaks at 0.0.
        let mixed = [
            LimitProvider(provider: "mixed", status: "ok", stale: false, planLabel: "", windows: [
                LimitWindow(label: "a", kind: "session", usedPercent: -0.0),
                LimitWindow(label: "b", kind: "weekly", usedPercent: 0.0),
            ]),
            LimitProvider(provider: "pos", status: "ok", stale: false, planLabel: "", windows: [LimitWindow(label: "", kind: "session", usedPercent: 0.0)]),
        ]
        #expect(mixed[0].peakUsedPercent()?.sign == .plus)
        #expect(mixed.inLayoutOrder(LimitLayout()).map(\.provider) == ["mixed", "pos"])
        #expect(ModelsCompat.greater(.nan, .infinity))
        #expect(!ModelsCompat.greater(1, .nan))
        #expect(!ModelsCompat.greater(1, 1))
    }

    @Test func rawControlCharactersInStringsAreKeptLikeKotlinx() throws {
        // kotlinx 1.9.0 accepts unescaped control characters inside strings.
        let snapshot = try StatsParser.parse("{\"updatedAt\":\"a\nb\tc\"}")
        #expect(snapshot.updatedAt == "a\nb\tc")
    }

    @Test func booleansIgnoreCaseLikeKotlinx() throws {
        let snapshot = try StatsParser.parse(
            #"{"limits":{"providers":[{"provider":"a","stale":"TRUE","windows":[{"kind":"k","showMeter":"False"},{"kind":"m","showMeter":"falſe"},{"kind":"n","showMeter":"yes"}]}]}}"#
        )
        let provider = try #require(snapshot.providers.first)
        #expect(provider.stale)
        #expect(provider.windows.map(\.showMeter) == [false, false, true])
        #expect(!ModelsCompat.equalsIgnoreCase("tru", "true"))
        #expect(!ModelsCompat.equalsIgnoreCase("trüe", "true"))
        #expect(ModelsCompat.equalsIgnoreCase("\u{130}\u{131}\u{212A}\u{17F}", "iiks"))
    }

    @Test func kotlinStringHelpers() {
        #expect(ModelsCompat.isBlank(" \t\u{00A0}\u{2003}\u{1F}"))
        #expect(!ModelsCompat.isBlank("\u{85}"))
        #expect(ModelsCompat.trim("\u{00A0} USD \n") == "USD")
        #expect(ModelsCompat.take("2026-05-18T00", 10) == "2026-05-18")
        #expect(!ModelsCompat.isDayKey("２０26-05-18"))
        #expect(ModelsCompat.less("Z", "a"))
        #expect(ModelsCompat.toLong(-2.9) == -2)
        #expect(ModelsCompat.toLong(.nan) == 0)
        #expect(ModelsCompat.toInt32((1 << 32) + 7) == 7)
    }
}
