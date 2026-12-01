import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../ShareCardTest.kt.
@Suite struct ShareCardTests {
    private let defaultToday = LocalDate(year: 2026, month: 10, day: 31)

    private func close(_ actual: Float?, _ expected: Float, _ tolerance: Float = 0.001) -> Bool {
        guard let actual else { return false }
        return abs(actual - expected) <= tolerance
    }

    private func cardKind(_ card: ShareCard) -> String {
        switch card {
        case .tokens: return "tokens"
        case .cost: return "cost"
        case .models: return "models"
        case .tools: return "tools"
        case .trend: return "trend"
        }
    }

    private func singleTokens(_ cards: [ShareCard]) throws -> ShareCard.Tokens {
        let matches = cards.compactMap { card -> ShareCard.Tokens? in
            if case .tokens(let value) = card { return value }
            return nil
        }
        try #require(matches.count == 1)
        return matches[0]
    }

    private func singleCost(_ cards: [ShareCard]) throws -> ShareCard.Cost {
        let matches = cards.compactMap { card -> ShareCard.Cost? in
            if case .cost(let value) = card { return value }
            return nil
        }
        try #require(matches.count == 1)
        return matches[0]
    }

    private func singleModels(_ cards: [ShareCard]) throws -> ShareCard.Models {
        let matches = cards.compactMap { card -> ShareCard.Models? in
            if case .models(let value) = card { return value }
            return nil
        }
        try #require(matches.count == 1)
        return matches[0]
    }

    private func singleTools(_ cards: [ShareCard]) throws -> ShareCard.Tools {
        let matches = cards.compactMap { card -> ShareCard.Tools? in
            if case .tools(let value) = card { return value }
            return nil
        }
        try #require(matches.count == 1)
        return matches[0]
    }

    private func singleTrend(_ cards: [ShareCard]) throws -> ShareCard.Trend {
        let matches = cards.compactMap { card -> ShareCard.Trend? in
            if case .trend(let value) = card { return value }
            return nil
        }
        try #require(matches.count == 1)
        return matches[0]
    }

    private func singleCell(_ heat: ShareHeat, date: String) throws -> ShareCell {
        let matches = heat.cells.filter { $0.date == date }
        try #require(matches.count == 1)
        return matches[0]
    }

    @Test func emptyUsageProducesNoCards() {
        #expect(shareCards(StatsSnapshot(), period: .today, today: defaultToday).isEmpty)
    }

    @Test func zeroTokenRowsAreDroppedAndMissingKindsStayHidden() throws {
        let snapshot = StatsSnapshot(
            today: PeriodSummary(
                totalTokens: 100,
                costUsd: 1.5,
                clients: [ClientUsage(id: "cursor", tokens: 0, costUsd: 0.0), ClientUsage(id: "codex", tokens: 80, costUsd: 1.0)],
                models: []
            )
        )
        let cards = shareCards(snapshot, period: .today, today: defaultToday)
        #expect(cards.map(cardKind) == ["tokens", "cost", "tools"])
        let tools = try singleTools(cards)
        #expect(tools.rows.map(\.id) == ["codex"])
        try #require(tools.rows.count == 1)
        #expect(close(tools.rows[0].fraction, 0.8, 0.001))
    }

    @Test func ranksKeepTheThreeLargest() throws {
        let models = (1...5).map { ClientUsage(id: "m\($0)", tokens: $0 * 10, costUsd: 0.0) }
        let snapshot = StatsSnapshot(today: PeriodSummary(totalTokens: 150, models: models))
        let rows = try singleModels(shareCards(snapshot, period: .today, today: defaultToday)).rows
        #expect(rows.map(\.id) == ["m5", "m4", "m3"])
    }

    @Test func todayShowsEachDayOfTheMonth() throws {
        let daily = (1...20).map {
            DayUsage(date: LocalDate(year: 2026, month: 10, day: $0).description, tokens: $0 * 1_000, costUsd: 0.0)
        }
        let snapshot = StatsSnapshot(today: PeriodSummary(totalTokens: 1), daily: daily)
        let cards = shareCards(snapshot, period: .today, today: LocalDate(year: 2026, month: 10, day: 20))
        let tokens = try singleTokens(cards)
        #expect(tokens.bars.count == 20)
        #expect(tokens.bars.first?.label == "10/1")
        #expect(tokens.bars.last?.label == "10/20")
        #expect(tokens.bars.map(\.tokens).max() == 20_000)
        let trend = try singleTrend(cards)
        let heat = try #require(trend.heat)
        #expect(trend.bars.isEmpty)
        #expect(heat.cells.first?.date == "2026-09-27")
        #expect(heat.cells.last?.date == "2026-10-20")
        #expect(try singleCell(heat, date: "2026-10-20").mark == .today)
        #expect(try singleCell(heat, date: "2026-10-01").mark == .none)
        #expect(trend.caption == "10/1 – 10/20 · 210K")
    }

    @Test func monthShowsWeeks() throws {
        let daily = (1...20).map {
            DayUsage(date: LocalDate(year: 2026, month: 10, day: $0).description, tokens: $0 * 1_000, costUsd: 0.0)
        }
        let snapshot = StatsSnapshot(month: PeriodSummary(totalTokens: 1), daily: daily)
        let cards = shareCards(snapshot, period: .month, today: LocalDate(year: 2026, month: 10, day: 20))
        let tokens = try singleTokens(cards)
        #expect(tokens.bars.map(\.label) == ["10/1–10/4", "10/5–10/11", "10/12–10/18", "10/19–10/20"])
        #expect(tokens.bars.map(\.tokens) == [10_000, 56_000, 105_000, 39_000])
        #expect(tokens.bars.map(\.tokens).max() == 105_000)
        #expect(tokens.axisStart == "10/1")
        #expect(tokens.axisEnd == "10/20")
        let heat = try #require(try singleTrend(cards).heat)
        #expect(try singleCell(heat, date: "2026-10-01").mark == .month)
        #expect(try singleCell(heat, date: "2026-10-20").mark == .today)
        #expect(try singleCell(heat, date: "2026-09-27").mark == .none)
    }

    @Test func allTimeUsesAFixedYearHeatmap() throws {
        let today = LocalDate(year: 2026, month: 10, day: 31)
        let snapshot = StatsSnapshot(
            allTime: PeriodSummary(totalTokens: 1),
            daily: [
                DayUsage(date: "2026-09-15", tokens: 50, costUsd: 0.0),
                DayUsage(date: "2026-10-01", tokens: 100, costUsd: 0.0),
                DayUsage(date: "2026-10-31", tokens: 400, costUsd: 0.0),
            ]
        )
        let cards = shareCards(snapshot, period: .allTime, today: today)
        let tokens = try singleTokens(cards)
        #expect(tokens.bars.map(\.label) == ["2026/9", "2026/10"])
        #expect(tokens.axisStart == "2026/9")
        #expect(tokens.axisEnd == "2026/10")
        let trend = try singleTrend(cards)
        let heat = try #require(trend.heat)
        #expect(trend.bars.isEmpty)
        #expect(!heat.cells.contains { $0.date == "2025-11-01" })
        #expect(heat.cells.first?.date == "2026-09-13")
        #expect(heat.cells.last?.date == "2026-10-31")
        #expect(heat.cells.last?.mark == .today)
        #expect(try singleCell(heat, date: "2026-10-01").mark == .month)
        #expect(try singleCell(heat, date: "2026-09-15").mark == .none)
        #expect(try singleCell(heat, date: "2026-10-31").level == 4)
        #expect(try singleCell(heat, date: "2026-10-01").level == 2)
        #expect(try singleCell(heat, date: "2026-09-15").level == 1)
        #expect(heat.months.map(\.label) == ["2026/9", "10月"])
        #expect(trend.caption == "9/15 – 10/31 · 550")
    }

    @Test func monthlyTotalsDoNotExtendTheHeatmap() throws {
        let today = LocalDate(year: 2026, month: 10, day: 31)
        let snapshot = StatsSnapshot(
            allTime: PeriodSummary(totalTokens: 1),
            daily: [DayUsage(date: "2026-10-31", tokens: 20, costUsd: 0.0)],
            monthly: [MonthUsage(month: "2025-11", tokens: 10, costUsd: 0.0), MonthUsage(month: "2026-10", tokens: 20, costUsd: 0.0)]
        )
        let trend = try singleTrend(shareCards(snapshot, period: .allTime, today: today))
        let heat = try #require(trend.heat)
        #expect(!heat.cells.contains { $0.date.hasPrefix("2025-") })
        #expect(heat.cells.first?.date == "2026-10-25")
        #expect(heat.cells.last?.date == "2026-10-31")
        #expect(heat.months.first?.label == "2026/10")
        #expect(trend.caption == "10/31 · 20")
    }

    @Test func allTimeHeatmapUsesTheDailyArchive() throws {
        let today = LocalDate(year: 2026, month: 10, day: 31)
        let snapshot = StatsSnapshot(
            allTime: PeriodSummary(totalTokens: 1),
            daily: [DayUsage(date: "2026-10-31", tokens: 5, costUsd: 0.0)],
            monthly: [MonthUsage(month: "2024-01", tokens: 999, costUsd: 0.0)],
            historyDaily: [
                DayUsage(date: "2025-11-02", tokens: 10, costUsd: 0.0),
                DayUsage(date: "2026-10-01", tokens: 40, costUsd: 0.0),
                DayUsage(date: "2026-10-31", tokens: 80, costUsd: 0.0),
            ]
        )
        let heat = try #require(try singleTrend(shareCards(snapshot, period: .allTime, today: today)).heat)
        #expect(heat.cells.first?.date == "2025-11-02")
        #expect(try singleCell(heat, date: "2025-11-02").tokens == 10)
        #expect(try singleCell(heat, date: "2026-10-31").tokens == 5)
        #expect(!heat.cells.contains { $0.date.hasPrefix("2024-") })
        #expect(try singleCell(heat, date: "2026-10-01").level == 4)
        #expect(try singleCell(heat, date: "2025-11-02").level == 2)
    }

    @Test func todayAndMonthHeatmapsStayInsideTheCurrentMonth() throws {
        let today = LocalDate(year: 2026, month: 10, day: 20)
        let snapshot = StatsSnapshot(
            today: PeriodSummary(totalTokens: 1),
            month: PeriodSummary(totalTokens: 1),
            daily: [DayUsage(date: "2026-10-20", tokens: 100, costUsd: 0.0)],
            historyDaily: [
                DayUsage(date: "2025-11-02", tokens: 10_000, costUsd: 0.0),
                DayUsage(date: "2026-10-01", tokens: 20, costUsd: 0.0),
                DayUsage(date: "2026-10-20", tokens: 50, costUsd: 0.0),
            ]
        )
        let heat = try #require(try singleTrend(shareCards(snapshot, period: .today, today: today)).heat)
        #expect(!heat.cells.contains { $0.date.hasPrefix("2025-") })
        #expect(heat.cells.first?.date == "2026-09-27")
        #expect(heat.cells.last?.date == "2026-10-20")
        #expect(try singleCell(heat, date: "2026-10-20").level == 4)
        #expect(try singleCell(heat, date: "2026-10-01").level == 1)
        #expect(try singleCell(heat, date: "2026-10-01").mark == .none)
        let month = try #require(try singleTrend(shareCards(snapshot, period: .month, today: today)).heat)
        #expect(month.cells.first?.date == "2026-09-27")
        #expect(try singleCell(month, date: "2026-10-01").mark == .month)
        #expect(try singleCell(month, date: "2026-10-20").level == 4)
    }

    @Test func todayComparesWithYesterdayAndOtherPeriodsDoNot() throws {
        let snapshot = StatsSnapshot(
            today: PeriodSummary(totalTokens: 150, costUsd: 3.0),
            month: PeriodSummary(totalTokens: 150, costUsd: 3.0),
            daily: [
                DayUsage(date: "2026-10-30", tokens: 100, costUsd: 2.0),
                DayUsage(date: "2026-10-31", tokens: 150, costUsd: 3.0),
            ]
        )
        let today = shareCards(snapshot, period: .today, today: defaultToday)
        #expect(close(try singleTokens(today).change, 0.5, 0.001))
        #expect(close(try singleCost(today).change, 0.5, 0.001))
        let month = shareCards(snapshot, period: .month, today: defaultToday)
        #expect(try singleTokens(month).change == nil)
        #expect(try singleCost(month).change == nil)
    }

    @Test func aFlatZeroSeriesIsOmitted() {
        let snapshot = StatsSnapshot(
            month: PeriodSummary(totalTokens: 10, costUsd: 1.0),
            daily: [
                DayUsage(date: "2026-10-01", tokens: 0, costUsd: 0.0),
                DayUsage(date: "2026-10-02", tokens: nil, costUsd: nil),
            ]
        )
        let cards = shareCards(snapshot, period: .month, today: LocalDate(year: 2026, month: 10, day: 2))
        #expect(!cards.contains { card in
            if case .trend = card { return true }
            return false
        })
    }

    // MARK: Additional date label and year-boundary checks (not in the Android tests)

    @Test func dateLabelsAndJanuaryHeatmapYearMarker() throws {
        #expect(shareDateLabel("2026-10-01") == "10/1")
        #expect(shareDateLabel("2026-09") == "2026/9")
        #expect(shareDateLabel("invalid") == "invalid")
        #expect(shareDateLabel("2026-xx-01") == "2026-xx-01")

        let today = LocalDate(year: 2026, month: 2, day: 5)
        let snapshot = StatsSnapshot(
            allTime: PeriodSummary(totalTokens: 10),
            daily: [
                DayUsage(date: "2025-12-20", tokens: 5, costUsd: 1.0),
                DayUsage(date: "2026-01-10", tokens: 10, costUsd: 2.0),
                DayUsage(date: "2026-02-05", tokens: 15, costUsd: 3.0),
            ]
        )
        let cards = shareCards(snapshot, period: .allTime, today: today)
        let heat = try #require(try singleTrend(cards).heat)
        #expect(heat.months.map(\.label) == ["2025/12", "2026/1", "2月"])
        let cost = try singleCost(cards)
        #expect(cost.series == [1.0, 2.0, 3.0])
    }
}
