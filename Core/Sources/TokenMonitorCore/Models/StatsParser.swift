import Foundation

/// Why a hub body could not be read as stats or history.
public enum StatsParseError: Error, Sendable, Hashable {
    /// The body is not valid JSON.
    case invalidJSON
    /// The JSON does not have the expected shape; the value names the part.
    case unexpectedShape(String)
}

/// Reads `/api/stats` and `/api/history` bodies. Missing, null or wrong-typed fields fall
/// back to empty values instead of failing, like the Android parser.
public enum StatsParser {
    public static func parse(_ body: String, today: LocalDate = .today()) throws -> StatsSnapshot {
        try parseElement(parseJSON(body), today: today)
    }

    static func parseElement(_ root: JSONValue, today: LocalDate = .today()) throws -> StatsSnapshot {
        guard case .object(let objectRoot) = root else { throw StatsParseError.unexpectedShape("stats root") }
        let periods = objectRoot.child("periods")
        let limits = objectRoot.child("limits")
        let todayPeriod = period(periods?.child("today"))
        let history = history(objectRoot, today: today, todayPeriod: todayPeriod)
        return StatsSnapshot(
            updatedAt: objectRoot.text("updatedAt"),
            staleAfterMs: objectRoot["staleAfterMs"].asDoubleOrNull.map(ModelsCompat.toLong),
            today: todayPeriod,
            month: period(periods?.child("month")),
            allTime: period(periods?.child("allTime")),
            providers: providers(limits),
            limitsUpdatedAt: nonEmpty(limits?.text("updatedAt")),
            devices: devices(objectRoot),
            week: history.week,
            daily: history.daily,
            monthly: history.monthly,
            history: history.summary,
            historyRevision: objectRoot.text("historyRevision")
        )
    }

    /// Every day of a `/api/history` body, oldest first.
    public static func parseHistoryDays(_ body: String) throws -> [DayUsage] {
        guard case .object(let root) = try parseJSON(body), let daily = root["daily"].asArray else {
            throw StatsParseError.unexpectedShape("history")
        }
        let days = daily.compactMap { element -> DayUsage? in
            guard let day = Optional(element).asObject else { return nil }
            let date = ModelsCompat.take(day.text("date"), 10)
            guard ModelsCompat.isDayKey(date) else { return nil }
            return DayUsage(date: date, tokens: day["tokens"].asLong, costUsd: day["cost"].asDoubleOrNull ?? 0)
        }
        return ModelsCompat.stableSorted(days) { ModelsCompat.less($0.date, $1.date) }
    }

    private static func parseJSON(_ body: String) throws -> JSONValue {
        do {
            return try JSONValue.parse(body)
        } catch {
            throw StatsParseError.invalidJSON
        }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    private static func period(_ node: JSONObject?) -> PeriodSummary {
        guard let node else { return PeriodSummary() }
        let totalTokens = node["totalTokens"].asLong
        let costUsd = node["costUsd"].asDoubleOrNull ?? 0
        return PeriodSummary(
            totalTokens: totalTokens,
            costUsd: costUsd,
            clients: attribution(node, "clients", "clientCosts", remainder: false, totalTokens, costUsd),
            models: attribution(node, "models", "modelCosts", remainder: true, totalTokens, costUsd),
            toolModels: toolModels(node)
        )
    }

    private static func byTokensThenId(_ lhs: ClientUsage, _ rhs: ClientUsage) -> Bool {
        if lhs.tokens != rhs.tokens { return lhs.tokens > rhs.tokens }
        return ModelsCompat.less(lhs.id, rhs.id)
    }

    private static func toolModels(_ node: JSONObject) -> [ToolModelUsage] {
        guard let tools = node["clientModels"].asObject else { return [] }
        let groups = tools.entries.compactMap { toolId, value -> ToolModelUsage? in
            if ModelsCompat.isBlank(toolId) { return nil }
            let rows = (Optional(value).asObject?.entries ?? []).compactMap { modelId, tokens -> ClientUsage? in
                guard let amount = Optional(tokens).asDoubleOrNull.map(ModelsCompat.toLong) else { return nil }
                if ModelsCompat.isBlank(modelId) || amount <= 0 { return nil }
                return ClientUsage(id: modelId, tokens: amount, costUsd: 0)
            }
            let models = ModelsCompat.stableSorted(rows, by: byTokensThenId)
            if models.isEmpty { return nil }
            return ToolModelUsage(toolId: toolId, models: models)
        }
        return ModelsCompat.stableSorted(groups) { lhs, rhs in
            let left = ModelsCompat.wrappingSum(lhs.models.map(\.tokens))
            let right = ModelsCompat.wrappingSum(rhs.models.map(\.tokens))
            if left != right { return left > right }
            return ModelsCompat.less(lhs.toolId, rhs.toolId)
        }
    }

    private static func attribution(
        _ node: JSONObject,
        _ tokensKey: String,
        _ costsKey: String,
        remainder: Bool,
        _ totalTokens: Int,
        _ totalCost: Double
    ) -> [ClientUsage] {
        let tokens = numberMap(node, tokensKey)
        let costs = numberMap(node, costsKey)
        // Kotlin `tokens.keys + costs.keys` is a LinkedHashSet: token keys first, in order.
        let ids = ModelsCompat.distinct(tokens.keys + costs.keys).filter { !ModelsCompat.isBlank($0) }
        var rows = ids.map { id in
            ClientUsage(
                id: id,
                tokens: tokens.values[id].map(ModelsCompat.toLong) ?? 0,
                costUsd: costs.values[id] ?? 0
            )
        }
        if remainder && !rows.isEmpty {
            let gap = totalTokens &- ModelsCompat.wrappingSum(rows.map(\.tokens))
            if gap > 0 {
                let rawCostGap = totalCost - rows.reduce(0.0) { $0 + $1.costUsd }
                // Kotlin `coerceAtLeast(0.0)`: NaN stays NaN.
                let costGap = rawCostGap < 0 ? 0 : rawCostGap
                rows.append(ClientUsage(id: unattributedId, tokens: gap, costUsd: costGap))
            }
        }
        return ModelsCompat.stableSorted(rows, by: byTokensThenId)
    }

    private static func providers(_ limits: JSONObject?) -> [LimitProvider] {
        guard let array = limits?["providers"].asArray else { return [] }
        return array.compactMap { element -> LimitProvider? in
            guard let node = Optional(element).asObject else { return nil }
            let provider = node.text("provider")
            if provider.isEmpty { return nil }
            let plan = ModelsCompat.ifBlank(node.text("planLabel"), node.text("accountLabel"))
            return LimitProvider(
                provider: provider,
                status: ModelsCompat.ifBlank(node.text("status"), "ok"),
                stale: node["stale"].asBooleanOrNull == true,
                planLabel: plan,
                accountKey: node.text("accountKey"),
                windows: windows(node)
            )
        }
    }

    private static func windows(_ provider: JSONObject) -> [LimitWindow] {
        guard let array = provider["windows"].asArray else { return [] }
        return array.compactMap { element -> LimitWindow? in
            guard let node = Optional(element).asObject else { return nil }
            let kind = node.text("kind")
            let label = ModelsCompat.ifBlank(node.text("label"), kind)
            return LimitWindow(
                label: label,
                kind: kind,
                usedPercent: node["usedPercent"].asDoubleOrNull,
                remaining: node["remaining"].asDoubleOrNull,
                currency: nonEmpty(node.text("currency")),
                metric: nonEmpty(node.text("metric")),
                resetsAt: nonEmpty(node.text("resetsAt")),
                showMeter: node["showMeter"].asBooleanOrNull ?? true
            )
        }
    }

    private static func devices(_ root: JSONObject) -> [DeviceSummary] {
        guard let array = root["devices"].asArray else { return [] }
        return array.compactMap { element -> DeviceSummary? in
            guard let node = Optional(element).asObject else { return nil }
            let deviceId = node.text("deviceId")
            if deviceId.isEmpty { return nil }
            let hostname = ModelsCompat.ifBlank(node.text("hostname"), deviceId)
            let periods = node.child("periods")
            return DeviceSummary(
                deviceId: deviceId,
                hostname: hostname,
                stale: node["stale"].asBooleanOrNull == true,
                ageMs: node["ageMs"].asDoubleOrNull.map(ModelsCompat.toLong),
                todayTokens: periodTokens(periods, "today"),
                monthTokens: periodTokens(periods, "month"),
                allTimeTokens: periodTokens(periods, "allTime"),
                updatedAt: nonEmpty(node.text("updatedAt")),
                receivedAt: nonEmpty(node.text("receivedAt"))
            )
        }
    }

    private static func periodTokens(_ periods: JSONObject?, _ name: String) -> Int {
        periods?.child(name)?["totalTokens"].asLong ?? 0
    }

    private struct ParsedHistory {
        var week: [DayUsage]
        var daily: [DayUsage]
        var monthly: [MonthUsage]
        var summary: HistorySummary?

        static let empty = ParsedHistory(week: [], daily: [], monthly: [], summary: nil)
    }

    private static func history(
        _ root: JSONObject,
        today: LocalDate,
        todayPeriod: PeriodSummary
    ) -> ParsedHistory {
        // Missing, null and non-object previews all leave the history empty.
        guard let node = root["historyPreview"].asObject else { return .empty }
        var byDate: [String: (Int, Double)] = [:]
        for element in node["daily"].asArray ?? [] {
            guard let day = Optional(element).asObject else { continue }
            let date = ModelsCompat.take(day.text("date"), 10)
            guard ModelsCompat.isDayKey(date) else { continue }
            byDate[date] = (day["tokens"].asLong, day["cost"].asDoubleOrNull ?? 0)
        }
        var byMonth: [String: (Int, Double)] = [:]
        for element in node["monthly"].asArray ?? [] {
            guard let month = Optional(element).asObject else { continue }
            let key = ModelsCompat.take(month.text("month"), 7)
            guard ModelsCompat.isMonthKey(key) else { continue }
            byMonth[key] = (month["tokens"].asLong, month["cost"].asDoubleOrNull ?? 0)
        }
        let todayKey = today.description
        func slot(_ date: String) -> DayUsage {
            if date == todayKey { return DayUsage(date: date, tokens: todayPeriod.totalTokens, costUsd: todayPeriod.costUsd) }
            guard let row = byDate[date] else { return DayUsage(date: date, tokens: nil, costUsd: nil) }
            return DayUsage(date: date, tokens: row.0, costUsd: row.1)
        }
        let week = (0...6).reversed().map { slot(today.minusDays($0).description) }
        let daily = (0...29).reversed().map { slot(today.minusDays($0).description) }
        let monthly = (0...11).reversed().map { offset -> MonthUsage in
            let key = today.yearMonthKey(minusMonths: offset)
            let row = byMonth[key]
            return MonthUsage(month: key, tokens: row?.0 ?? 0, costUsd: row?.1 ?? 0)
        }
        return ParsedHistory(week: week, daily: daily, monthly: monthly, summary: summary(node.child("summary")))
    }

    private static func summary(_ node: JSONObject?) -> HistorySummary? {
        guard let node else { return nil }
        return HistorySummary(
            totalTokens: node["totalTokens"].asLong,
            costUsd: node["totalCost"].asDoubleOrNull ?? 0,
            activeDays: ModelsCompat.toInt32(node["activeDays"].asLong),
            currentStreak: ModelsCompat.toInt32(node["currentStreak"].asLong),
            peakDayTokens: node["peakDayTokens"].asLong,
            favoriteModel: node.text("favoriteModel"),
            messages: node["messages"].asLong,
            activeTimeMs: node["activeTimeMs"].asLong
        )
    }

    /// The numeric entries of an object field, keys in document order.
    private static func numberMap(_ node: JSONObject, _ name: String) -> (keys: [String], values: [String: Double]) {
        guard let objectNode = node[name].asObject else { return ([], [:]) }
        var keys: [String] = []
        var values: [String: Double] = [:]
        for (key, value) in objectNode.entries {
            guard let number = Optional(value).asDoubleOrNull else { continue }
            keys.append(key)
            values[key] = number
        }
        return (keys, values)
    }
}
