import Foundation

public enum PeriodId: String, Sendable, Hashable, CaseIterable {
    case today
    case month
    case allTime
}

/// Id of the synthetic model row that holds tokens the hub did not attribute to a model.
public let unattributedId = "\u{0}unattributed"

public struct ClientUsage: Sendable, Hashable {
    public var id: String
    public var tokens: Int
    public var costUsd: Double

    public init(id: String, tokens: Int, costUsd: Double) {
        self.id = id
        self.tokens = tokens
        self.costUsd = costUsd
    }
}

public struct ToolModelUsage: Sendable, Hashable {
    public var toolId: String
    public var models: [ClientUsage]

    public init(toolId: String, models: [ClientUsage] = []) {
        self.toolId = toolId
        self.models = models
    }
}

public struct PeriodSummary: Sendable, Hashable {
    public var totalTokens: Int
    public var costUsd: Double
    public var clients: [ClientUsage]
    public var models: [ClientUsage]
    public var toolModels: [ToolModelUsage]

    public init(
        totalTokens: Int = 0,
        costUsd: Double = 0,
        clients: [ClientUsage] = [],
        models: [ClientUsage] = [],
        toolModels: [ToolModelUsage] = []
    ) {
        self.totalTokens = totalTokens
        self.costUsd = costUsd
        self.clients = clients
        self.models = models
        self.toolModels = toolModels
    }
}

public struct LimitWindow: Sendable, Hashable {
    public var label: String
    public var kind: String
    public var usedPercent: Double?
    public var remaining: Double?
    public var currency: String?
    public var metric: String?
    public var resetsAt: String?
    public var showMeter: Bool

    public init(
        label: String,
        kind: String,
        usedPercent: Double? = nil,
        remaining: Double? = nil,
        currency: String? = nil,
        metric: String? = nil,
        resetsAt: String? = nil,
        showMeter: Bool = true
    ) {
        self.label = label
        self.kind = kind
        self.usedPercent = usedPercent
        self.remaining = remaining
        self.currency = currency
        self.metric = metric
        self.resetsAt = resetsAt
        self.showMeter = showMeter
    }
}

public struct LimitProvider: Sendable, Hashable {
    public var provider: String
    public var status: String
    public var stale: Bool
    public var planLabel: String
    public var accountKey: String
    public var windows: [LimitWindow]

    public init(
        provider: String,
        status: String,
        stale: Bool,
        planLabel: String,
        accountKey: String = "",
        windows: [LimitWindow] = []
    ) {
        self.provider = provider
        self.status = status
        self.stale = stale
        self.planLabel = planLabel
        self.accountKey = accountKey
        self.windows = windows
    }
}

public struct DeviceSummary: Sendable, Hashable {
    public var deviceId: String
    public var hostname: String
    public var stale: Bool
    public var ageMs: Int?
    public var todayTokens: Int
    public var monthTokens: Int
    public var allTimeTokens: Int
    public var updatedAt: String?
    public var receivedAt: String?

    public init(
        deviceId: String,
        hostname: String,
        stale: Bool,
        ageMs: Int? = nil,
        todayTokens: Int = 0,
        monthTokens: Int = 0,
        allTimeTokens: Int = 0,
        updatedAt: String? = nil,
        receivedAt: String? = nil
    ) {
        self.deviceId = deviceId
        self.hostname = hostname
        self.stale = stale
        self.ageMs = ageMs
        self.todayTokens = todayTokens
        self.monthTokens = monthTokens
        self.allTimeTokens = allTimeTokens
        self.updatedAt = updatedAt
        self.receivedAt = receivedAt
    }

    public func tokens(_ period: PeriodId) -> Int {
        switch period {
        case .today: return todayTokens
        case .month: return monthTokens
        case .allTime: return allTimeTokens
        }
    }
}

public struct DayUsage: Sendable, Hashable {
    public var date: String
    public var tokens: Int?
    public var costUsd: Double?

    public init(date: String, tokens: Int? = nil, costUsd: Double? = nil) {
        self.date = date
        self.tokens = tokens
        self.costUsd = costUsd
    }
}

public struct MonthUsage: Sendable, Hashable {
    public var month: String
    public var tokens: Int
    public var costUsd: Double

    public init(month: String, tokens: Int = 0, costUsd: Double = 0) {
        self.month = month
        self.tokens = tokens
        self.costUsd = costUsd
    }
}

public struct HistorySummary: Sendable, Hashable {
    public var totalTokens: Int
    public var costUsd: Double
    public var activeDays: Int
    public var currentStreak: Int
    public var peakDayTokens: Int
    public var favoriteModel: String
    public var messages: Int
    public var activeTimeMs: Int

    public init(
        totalTokens: Int = 0,
        costUsd: Double = 0,
        activeDays: Int = 0,
        currentStreak: Int = 0,
        peakDayTokens: Int = 0,
        favoriteModel: String = "",
        messages: Int = 0,
        activeTimeMs: Int = 0
    ) {
        self.totalTokens = totalTokens
        self.costUsd = costUsd
        self.activeDays = activeDays
        self.currentStreak = currentStreak
        self.peakDayTokens = peakDayTokens
        self.favoriteModel = favoriteModel
        self.messages = messages
        self.activeTimeMs = activeTimeMs
    }
}

public struct StatsSnapshot: Sendable, Hashable {
    public var updatedAt: String
    public var staleAfterMs: Int?
    public var today: PeriodSummary
    public var month: PeriodSummary
    public var allTime: PeriodSummary
    public var providers: [LimitProvider]
    public var limitsUpdatedAt: String?
    public var devices: [DeviceSummary]
    public var week: [DayUsage]
    public var daily: [DayUsage]
    public var monthly: [MonthUsage]
    public var history: HistorySummary?
    public var historyRevision: String
    public var historyDaily: [DayUsage]

    public init(
        updatedAt: String = "",
        staleAfterMs: Int? = nil,
        today: PeriodSummary = PeriodSummary(),
        month: PeriodSummary = PeriodSummary(),
        allTime: PeriodSummary = PeriodSummary(),
        providers: [LimitProvider] = [],
        limitsUpdatedAt: String? = nil,
        devices: [DeviceSummary] = [],
        week: [DayUsage] = [],
        daily: [DayUsage] = [],
        monthly: [MonthUsage] = [],
        history: HistorySummary? = nil,
        historyRevision: String = "",
        historyDaily: [DayUsage] = []
    ) {
        self.updatedAt = updatedAt
        self.staleAfterMs = staleAfterMs
        self.today = today
        self.month = month
        self.allTime = allTime
        self.providers = providers
        self.limitsUpdatedAt = limitsUpdatedAt
        self.devices = devices
        self.week = week
        self.daily = daily
        self.monthly = monthly
        self.history = history
        self.historyRevision = historyRevision
        self.historyDaily = historyDaily
    }

    public func period(_ id: PeriodId) -> PeriodSummary {
        switch id {
        case .today: return today
        case .month: return month
        case .allTime: return allTime
        }
    }

    public var anyDeviceStale: Bool { devices.contains { $0.stale } }
}

public struct MeteredWindow: Sendable, Hashable {
    public var provider: String
    public var label: String
    public var usedPercent: Double

    public init(provider: String, label: String, usedPercent: Double) {
        self.provider = provider
        self.label = label
        self.usedPercent = usedPercent
    }
}

extension StatsSnapshot {
    /// Every window that shows a meter, highest use first (ties keep the hub's order).
    public func meteredWindows() -> [MeteredWindow] {
        let windows = providers.flatMap { provider in
            provider.windows.compactMap { window -> MeteredWindow? in
                guard let percent = window.usedPercent, window.showMeter, percent.isFinite, percent >= 0 else {
                    return nil
                }
                return MeteredWindow(
                    provider: provider.provider,
                    label: ModelsCompat.ifBlank(window.label, window.kind),
                    usedPercent: percent
                )
            }
        }
        return ModelsCompat.stableSorted(windows) { ModelsCompat.greater($0.usedPercent, $1.usedPercent) }
    }
}

public enum HubFailure: Sendable, Hashable, CaseIterable {
    case unreachable
    case unauthorized
    case secretRequired
    case hubStopping
    case malformed
    /// The saved hub address is plain http to a host outside the local network.
    case insecure
}

public struct DeviceFreshness: Sendable, Hashable {
    public var deviceId: String
    public var updatedAt: String?
    public var receivedAt: String?
    public var ageMs: Int?
    public var stale: Bool?

    public init(
        deviceId: String,
        updatedAt: String? = nil,
        receivedAt: String? = nil,
        ageMs: Int? = nil,
        stale: Bool? = nil
    ) {
        self.deviceId = deviceId
        self.updatedAt = updatedAt
        self.receivedAt = receivedAt
        self.ageMs = ageMs
        self.stale = stale
    }
}

public struct FreshnessUpdate: Sendable, Hashable {
    public var updatedAt: String?
    public var staleAfterMs: Int?
    public var limitsUpdatedAt: String?
    public var devices: [DeviceFreshness]

    public init(
        updatedAt: String? = nil,
        staleAfterMs: Int? = nil,
        limitsUpdatedAt: String? = nil,
        devices: [DeviceFreshness] = []
    ) {
        self.updatedAt = updatedAt
        self.staleAfterMs = staleAfterMs
        self.limitsUpdatedAt = limitsUpdatedAt
        self.devices = devices
    }
}

public enum HubOutcome: Sendable, Hashable {
    case stats(StatsSnapshot)
    case freshness(FreshnessUpdate)
    case failure(HubFailure)
}

extension StatsSnapshot {
    /// Applies a freshness event: only the fields it carries replace the snapshot's.
    public func applyFreshness(_ update: FreshnessUpdate) -> StatsSnapshot {
        let byId = Dictionary(update.devices.map { ($0.deviceId, $0) }, uniquingKeysWith: { _, last in last })
        var result = self
        result.updatedAt = update.updatedAt ?? updatedAt
        result.staleAfterMs = update.staleAfterMs ?? staleAfterMs
        result.limitsUpdatedAt = update.limitsUpdatedAt ?? limitsUpdatedAt
        result.devices = devices.map { device in
            guard let fresh = byId[device.deviceId] else { return device }
            var patched = device
            patched.updatedAt = fresh.updatedAt ?? device.updatedAt
            patched.receivedAt = fresh.receivedAt ?? device.receivedAt
            patched.ageMs = fresh.ageMs ?? device.ageMs
            patched.stale = fresh.stale ?? device.stale
            return patched
        }
        return result
    }

    fileprivate func retainDailyArchive(_ previous: StatsSnapshot?) -> StatsSnapshot {
        let archived = previous?.historyDaily ?? []
        if archived.isEmpty { return self }
        var result = self
        result.historyDaily = archived.overlayLiveToday(daily)
        return result
    }
}

/// The snapshot to show after `outcome`: new stats keep the previously loaded daily archive,
/// freshness patches the previous snapshot, and a failure keeps it unchanged.
public func reduceSnapshot(_ previous: StatsSnapshot?, _ outcome: HubOutcome) -> StatsSnapshot? {
    switch outcome {
    case .stats(let snapshot): return snapshot.retainDailyArchive(previous)
    case .freshness(let update): return previous?.applyFreshness(update)
    case .failure: return previous
    }
}

extension Array where Element == DayUsage {
    /// Replaces (or appends) the day of `preview`'s last row with that live row.
    public func overlayLiveToday(_ preview: [DayUsage]) -> [DayUsage] {
        guard let today = preview.last else { return self }
        let key = ModelsCompat.take(today.date, 10)
        if !ModelsCompat.isDayKey(key) { return self }
        let patched = map { row -> DayUsage in
            guard ModelsCompat.take(row.date, 10) == key else { return row }
            var updated = row
            updated.tokens = today.tokens
            updated.costUsd = today.costUsd
            return updated
        }
        return patched.contains { ModelsCompat.take($0.date, 10) == key } ? patched : patched + [today]
    }
}
