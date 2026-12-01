import Foundation

public enum ShareCard: Sendable, Hashable {
    public struct Tokens: Sendable, Hashable {
        public var tokens: Int
        public var costUsd: Double
        public var change: Float?
        public var bars: [ShareBar]
        public var axisStart: String
        public var axisEnd: String

        public init(
            tokens: Int,
            costUsd: Double,
            change: Float? = nil,
            bars: [ShareBar] = [],
            axisStart: String = "",
            axisEnd: String = ""
        ) {
            self.tokens = tokens
            self.costUsd = costUsd
            self.change = change
            self.bars = bars
            self.axisStart = axisStart
            self.axisEnd = axisEnd
        }
    }

    public struct Cost: Sendable, Hashable {
        public var costUsd: Double
        public var tokens: Int
        public var change: Float?
        public var series: [Double]
        public var start: String
        public var end: String

        public init(
            costUsd: Double,
            tokens: Int,
            change: Float? = nil,
            series: [Double] = [],
            start: String = "",
            end: String = ""
        ) {
            self.costUsd = costUsd
            self.tokens = tokens
            self.change = change
            self.series = series
            self.start = start
            self.end = end
        }
    }

    public struct Models: Sendable, Hashable {
        public var rows: [ShareRank]

        public init(rows: [ShareRank]) {
            self.rows = rows
        }
    }

    public struct Tools: Sendable, Hashable {
        public var rows: [ShareRank]

        public init(rows: [ShareRank]) {
            self.rows = rows
        }
    }

    public struct Trend: Sendable, Hashable {
        public var bars: [ShareBar]
        public var caption: String
        public var heat: ShareHeat?
        public var axisStart: String
        public var axisEnd: String

        public init(
            bars: [ShareBar] = [],
            caption: String = "",
            heat: ShareHeat? = nil,
            axisStart: String = "",
            axisEnd: String = ""
        ) {
            self.bars = bars
            self.caption = caption
            self.heat = heat
            self.axisStart = axisStart
            self.axisEnd = axisEnd
        }
    }

    case tokens(Tokens)
    case cost(Cost)
    case models(Models)
    case tools(Tools)
    case trend(Trend)
}

public struct ShareRank: Sendable, Hashable {
    public var id: String
    public var tokens: Int
    public var fraction: Float

    public init(id: String, tokens: Int, fraction: Float) {
        self.id = id
        self.tokens = tokens
        self.fraction = fraction
    }
}

public struct ShareBar: Sendable, Hashable {
    public var tokens: Int
    public var label: String

    public init(tokens: Int, label: String) {
        self.tokens = tokens
        self.label = label
    }
}

public enum ShareMark: Sendable, Hashable, CaseIterable {
    case none
    case month
    case today
}

public struct ShareCell: Sendable, Hashable {
    public var date: String
    public var tokens: Int
    public var level: Int
    public var mark: ShareMark
    public var column: Int
    public var row: Int

    public init(date: String, tokens: Int, level: Int, mark: ShareMark, column: Int, row: Int) {
        self.date = date
        self.tokens = tokens
        self.level = level
        self.mark = mark
        self.column = column
        self.row = row
    }
}

public struct ShareMonthLabel: Sendable, Hashable {
    public var column: Int
    public var label: String

    public init(column: Int, label: String) {
        self.column = column
        self.label = label
    }
}

public struct ShareHeat: Sendable, Hashable {
    public var cells: [ShareCell]
    public var weeks: Int
    public var months: [ShareMonthLabel]
    public var start: String
    public var end: String

    public init(
        cells: [ShareCell],
        weeks: Int,
        months: [ShareMonthLabel],
        start: String = "",
        end: String = ""
    ) {
        self.cells = cells
        self.weeks = weeks
        self.months = months
        self.start = start
        self.end = end
    }
}

public func shareCards(
    _ snapshot: StatsSnapshot,
    period: PeriodId,
    today: LocalDate = .today()
) -> [ShareCard] {
    let summary = snapshot.period(period)
    var cards: [ShareCard] = []
    let chart = periodChart(snapshot, period: period, today: today)
    if summary.totalTokens > 0 || (summary.costUsd.isFinite && summary.costUsd != 0.0) {
        let yesterday = period == .today ? snapshot.daily.dropLast().last : nil
        cards.append(
            .tokens(
                ShareCard.Tokens(
                    tokens: summary.totalTokens,
                    costUsd: summary.costUsd,
                    change: changeRatio(Double(summary.totalTokens), yesterday?.tokens.map(Double.init)),
                    bars: chart.bars,
                    axisStart: chart.start,
                    axisEnd: chart.end
                )
            )
        )
        cards.append(
            .cost(
                ShareCard.Cost(
                    costUsd: summary.costUsd,
                    tokens: summary.totalTokens,
                    change: changeRatio(summary.costUsd, yesterday?.costUsd),
                    series: costSeries(snapshot, period: period, today: today),
                    start: chart.start,
                    end: chart.end
                )
            )
        )
    }
    if let modelRows = ranks(summary.models, total: summary.totalTokens) {
        cards.append(.models(ShareCard.Models(rows: modelRows)))
    }
    if let toolRows = ranks(summary.clients, total: summary.totalTokens) {
        cards.append(.tools(ShareCard.Tools(rows: toolRows)))
    }
    if let trendCard = trend(chart) {
        cards.append(.trend(trendCard))
    }
    return cards
}

private func ranks(_ rows: [ClientUsage], total: Int) -> [ShareRank]? {
    if total <= 0 { return nil }
    let visible = Array(ModelsCompat.stableSorted(rows.filter { $0.tokens > 0 }) { $0.tokens > $1.tokens }.prefix(3))
    if visible.isEmpty { return nil }
    return visible.map { row in
        let fraction = min(max(Float(Double(row.tokens) / Double(total)), 0), 1)
        return ShareRank(id: row.id, tokens: row.tokens, fraction: fraction)
    }
}

private struct PeriodChart {
    let bars: [ShareBar]
    let heat: ShareHeat?
    let start: String
    let end: String
}

private func periodChart(_ snapshot: StatsSnapshot, period: PeriodId, today: LocalDate) -> PeriodChart {
    let bars: [ShareBar]
    switch period {
    case .today: bars = monthDayBars(snapshot, today: today)
    case .month: bars = monthWeekBars(snapshot, today: today)
    case .allTime: bars = allTimeMonthBars(snapshot, today: today)
    }
    let start: String
    let end: String
    switch period {
    case .allTime:
        start = bars.first?.label ?? ""
        end = bars.last?.label ?? ""
    case .today, .month:
        start = shareDateLabel(LocalDate(year: today.year, month: today.month, day: 1).description)
        end = shareDateLabel(today.description)
    }
    return PeriodChart(bars: bars, heat: historyHeat(snapshot, today: today, period: period), start: start, end: end)
}

private func monthDayBars(_ snapshot: StatsSnapshot, today: LocalDate) -> [ShareBar] {
    let tokens = tokenByDate(snapshot)
    return daysOfMonth(today).map { day in
        let key = day.description
        return ShareBar(tokens: tokens[key] ?? 0, label: shareDateLabel(key))
    }
}

private func monthWeekBars(_ snapshot: StatsSnapshot, today: LocalDate) -> [ShareBar] {
    let tokens = tokenByDate(snapshot)
    return weeksOfMonth(today).map { days in
        let first = shareDateLabel(days[0].description)
        let last = shareDateLabel(days[days.count - 1].description)
        let sum = ModelsCompat.wrappingSum(days.map { tokens[$0.description] ?? 0 })
        return ShareBar(tokens: sum, label: first == last ? first : "\(first)–\(last)")
    }
}

private struct MonthBucket {
    let key: String
    let tokens: Int
    let cost: Double
}

private func allTimeMonths(_ snapshot: StatsSnapshot, today: LocalDate) -> [MonthBucket] {
    var tokens: [String: Int] = [:]
    var costs: [String: Double] = [:]
    for month in snapshot.monthly {
        let key = ModelsCompat.take(month.month, 7)
        if key.utf16.count == 7 {
            tokens[key] = month.tokens
            costs[key] = month.costUsd
        }
    }
    if tokens.isEmpty {
        for day in snapshot.daily {
            let key = ModelsCompat.take(day.date, 7)
            if key.utf16.count == 7 {
                tokens[key] = (tokens[key] ?? 0) &+ (day.tokens ?? 0)
                costs[key] = (costs[key] ?? 0.0) + (day.costUsd ?? 0.0)
            }
        }
    }
    let keys = tokens.keys.filter { $0.utf16.count == 7 }.sorted(by: ModelsCompat.less)
    guard let firstKey = keys.first, let lastKey = keys.last,
          let start = parseMonthStart(firstKey),
          let lastMonth = parseMonthStart(lastKey) else {
        return []
    }
    let todayMonth = LocalDate(year: today.year, month: today.month, day: 1)
    let end = lastMonth.epochDay >= todayMonth.epochDay ? lastMonth : todayMonth
    var rows: [MonthBucket] = []
    var cursor = start
    while cursor.epochDay <= end.epochDay {
        let key = ModelsCompat.take(cursor.description, 7)
        rows.append(MonthBucket(key: key, tokens: tokens[key] ?? 0, cost: costs[key] ?? 0.0))
        cursor = cursor.month == 12
            ? LocalDate(year: cursor.year + 1, month: 1, day: 1)
            : LocalDate(year: cursor.year, month: cursor.month + 1, day: 1)
    }
    guard let first = rows.firstIndex(where: { $0.tokens > 0 }) else { return [] }
    return Array(rows.dropFirst(first))
}

private func allTimeMonthBars(_ snapshot: StatsSnapshot, today: LocalDate) -> [ShareBar] {
    allTimeMonths(snapshot, today: today).map { ShareBar(tokens: $0.tokens, label: shareDateLabel($0.key)) }
}

private func historyHeat(_ snapshot: StatsSnapshot, today: LocalDate, period: PeriodId) -> ShareHeat {
    let tokens = tokenByDate(snapshot)
    let rangeStart = heatStart(tokens.keys, today: today, period: period)
    let gridStart = rangeStart.minusDays(isoDayOfWeek(rangeStart) % 7)
    let monthKey = ModelsCompat.take(today.description, 7)
    let todayKey = today.description
    var dates: [LocalDate] = []
    var cursor = gridStart
    while cursor.epochDay <= today.epochDay {
        dates.append(cursor)
        cursor = LocalDate(epochDay: cursor.epochDay + 1)
    }
    let maxTokens = dates
        .filter { $0.epochDay >= rangeStart.epochDay }
        .map { tokens[$0.description] ?? 0 }
        .max() ?? 0
    var months: [ShareMonthLabel] = []
    var seen = Set<String>()
    let cells = dates.map { date -> ShareCell in
        let key = date.description
        let column = (date.epochDay - gridStart.epochDay) / 7
        let month = ModelsCompat.take(key, 7)
        if (date.day == 1 || date == rangeStart) && seen.insert(month).inserted {
            let label = (months.isEmpty || date.month == 1)
                ? "\(date.year)/\(date.month)"
                : "\(date.month)月"
            months.append(ShareMonthLabel(column: column, label: label))
        }
        let value = tokens[key] ?? 0
        let mark: ShareMark
        if key == todayKey {
            mark = .today
        } else if period != .today && key.hasPrefix(monthKey) {
            mark = .month
        } else {
            mark = .none
        }
        return ShareCell(
            date: key,
            tokens: value,
            level: heatLevel(value, max: maxTokens),
            mark: mark,
            column: column,
            row: isoDayOfWeek(date) % 7
        )
    }
    let weeks = cells.isEmpty ? 0 : (cells.map(\.column).max() ?? 0) + 1
    return ShareHeat(
        cells: cells,
        weeks: weeks,
        months: months,
        start: shareDateLabel(rangeStart.description),
        end: shareDateLabel(today.description)
    )
}

private func heatStart(_ dates: Dictionary<String, Int>.Keys, today: LocalDate, period: PeriodId) -> LocalDate {
    let monthStart = LocalDate(year: today.year, month: today.month, day: 1)
    if period != .allTime {
        return monthStart.epochDay > today.epochDay ? today : monthStart
    }
    guard let earliest = dates.filter({ $0.utf16.count == 10 }).min(by: ModelsCompat.less),
          let first = parseDay(earliest) else {
        return monthStart
    }
    return first.epochDay > today.epochDay ? today : first
}

private func daysOfMonth(_ today: LocalDate) -> [LocalDate] {
    var days: [LocalDate] = []
    var cursor = LocalDate(year: today.year, month: today.month, day: 1)
    while cursor.epochDay <= today.epochDay {
        days.append(cursor)
        cursor = LocalDate(epochDay: cursor.epochDay + 1)
    }
    return days
}

private func weeksOfMonth(_ today: LocalDate) -> [[LocalDate]] {
    var buckets: [Int: [LocalDate]] = [:]
    for day in daysOfMonth(today) {
        let monday = day.minusDays(isoDayOfWeek(day) - 1).epochDay
        buckets[monday, default: []].append(day)
    }
    return buckets.keys.sorted().map { buckets[$0] ?? [] }
}

private func tokenByDate(_ snapshot: StatsSnapshot) -> [String: Int] {
    var merged: [String: Int] = [:]
    for day in snapshot.historyDaily {
        let key = ModelsCompat.take(day.date, 10)
        if key.utf16.count == 10 {
            merged[key] = day.tokens ?? 0
        }
    }
    for day in snapshot.daily {
        let key = ModelsCompat.take(day.date, 10)
        if key.utf16.count == 10, let tokens = day.tokens {
            merged[key] = tokens
        }
    }
    return merged
}

private func costSeries(_ snapshot: StatsSnapshot, period: PeriodId, today: LocalDate) -> [Double] {
    var costs: [String: Double] = [:]
    for day in snapshot.daily {
        costs[ModelsCompat.take(day.date, 10)] = day.costUsd ?? 0.0
    }
    switch period {
    case .today:
        return daysOfMonth(today).map { costs[$0.description] ?? 0.0 }
    case .month:
        return weeksOfMonth(today).map { days in
            days.reduce(0.0) { $0 + (costs[$1.description] ?? 0.0) }
        }
    case .allTime:
        return allTimeMonths(snapshot, today: today).map(\.cost)
    }
}

private func heatLevel(_ tokens: Int, max: Int) -> Int {
    if max <= 0 || tokens <= 0 { return 0 }
    let ratio = Double(tokens) / Double(max)
    if ratio >= 0.75 { return 4 }
    if ratio >= 0.5 { return 3 }
    if ratio >= 0.25 { return 2 }
    return 1
}

private func changeRatio(_ current: Double, _ previous: Double?) -> Float? {
    guard let previous, previous.isFinite, previous > 0.0, current.isFinite else { return nil }
    return Float((current - previous) / previous)
}

private func trend(_ chart: PeriodChart) -> ShareCard.Trend? {
    if let heat = chart.heat {
        if heat.cells.allSatisfy({ $0.tokens <= 0 }) { return nil }
        return ShareCard.Trend(
            bars: [],
            caption: shareTrendCaption(heat.start, heat.end, ModelsCompat.wrappingSum(heat.cells.map(\.tokens))),
            heat: heat,
            axisStart: heat.start,
            axisEnd: heat.end
        )
    }
    if chart.bars.isEmpty || chart.bars.allSatisfy({ $0.tokens <= 0 }) { return nil }
    return ShareCard.Trend(
        bars: chart.bars,
        caption: shareTrendCaption(chart.start, chart.end, ModelsCompat.wrappingSum(chart.bars.map(\.tokens))),
        axisStart: chart.start,
        axisEnd: chart.end
    )
}

/// ISO-8601 day of week: Monday = 1, ..., Sunday = 7.
private func isoDayOfWeek(_ date: LocalDate) -> Int {
    (((date.epochDay + 3) % 7) + 7) % 7 + 1
}

private func parseDay(_ text: String) -> LocalDate? {
    guard ModelsCompat.isDayKey(text) else { return nil }
    let bytes = Array(text.utf8)
    let year = asciiDigits(bytes, 0, 4)
    let month = asciiDigits(bytes, 5, 2)
    let day = asciiDigits(bytes, 8, 2)
    guard (1...12).contains(month),
          (1...SurfacesCompat.daysInMonth(month, year: year)).contains(day) else {
        return nil
    }
    return LocalDate(year: year, month: month, day: day)
}

private func parseMonthStart(_ text: String) -> LocalDate? {
    guard ModelsCompat.isMonthKey(text) else { return nil }
    let bytes = Array(text.utf8)
    let year = asciiDigits(bytes, 0, 4)
    let month = asciiDigits(bytes, 5, 2)
    guard (1...12).contains(month) else { return nil }
    return LocalDate(year: year, month: month, day: 1)
}

private func asciiDigits(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> Int {
    var value = 0
    for index in offset..<(offset + count) {
        value = value * 10 + Int(bytes[index] - 0x30)
    }
    return value
}

internal func shareDateLabel(_ date: String) -> String {
    let parts = date.unicodeScalars
        .split(separator: "-", omittingEmptySubsequences: false)
        .map { String(String.UnicodeScalarView($0)) }
    let month = parts.count > 1 ? Int32(parts[1]) : nil
    switch parts.count {
    case 3:
        guard let month, let day = Int32(parts[2]) else { return date }
        return "\(month)/\(day)"
    case 2:
        guard let month else { return date }
        return "\(parts[0])/\(month)"
    default:
        return date
    }
}

internal func shareTrendCaption(_ start: String, _ end: String, _ tokens: Int) -> String {
    let range = start == end ? start : "\(start) – \(end)"
    return "\(range) · \(Format.compactTokens(tokens))"
}
