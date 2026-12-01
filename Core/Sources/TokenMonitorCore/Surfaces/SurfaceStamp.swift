import Foundation

public struct SurfaceStamp: Sendable, Hashable {
    public var todayTokens: Int
    public var todayCostUsd: Double
    public var monthTokens: Int
    public var monthCostUsd: Double
    public var weekTokens: [Int?]
    public var topModelId: String?
    public var topModelTokens: Int?
    public var topToolId: String?
    public var topToolTokens: Int?
    public var anyDeviceStale: Bool
    public var updatedMinute: String
    public var topQuotaPercent: Int?
    public var topQuotaProvider: String?
    public var topQuotaLabel: String?

    public init(
        todayTokens: Int,
        todayCostUsd: Double,
        monthTokens: Int,
        monthCostUsd: Double,
        weekTokens: [Int?],
        topModelId: String?,
        topModelTokens: Int?,
        topToolId: String?,
        topToolTokens: Int?,
        anyDeviceStale: Bool,
        updatedMinute: String,
        topQuotaPercent: Int?,
        topQuotaProvider: String?,
        topQuotaLabel: String?
    ) {
        self.todayTokens = todayTokens
        self.todayCostUsd = todayCostUsd
        self.monthTokens = monthTokens
        self.monthCostUsd = monthCostUsd
        self.weekTokens = weekTokens
        self.topModelId = topModelId
        self.topModelTokens = topModelTokens
        self.topToolId = topToolId
        self.topToolTokens = topToolTokens
        self.anyDeviceStale = anyDeviceStale
        self.updatedMinute = updatedMinute
        self.topQuotaPercent = topQuotaPercent
        self.topQuotaProvider = topQuotaProvider
        self.topQuotaLabel = topQuotaLabel
    }
}

extension StatsSnapshot {
    public func surfaceStamp(zone: TimeZone = .current) -> SurfaceStamp {
        let model = today.models.first { $0.tokens > 0 }
        let tool = today.clients.first { $0.tokens > 0 }
        let meter = meteredWindows().first
        return SurfaceStamp(
            todayTokens: today.totalTokens,
            todayCostUsd: displayedCost(today.costUsd),
            monthTokens: month.totalTokens,
            monthCostUsd: displayedCost(month.costUsd),
            weekTokens: week.map(\.tokens),
            topModelId: model?.id,
            topModelTokens: model?.tokens,
            topToolId: tool?.id,
            topToolTokens: tool?.tokens,
            anyDeviceStale: anyDeviceStale,
            updatedMinute: updatedMinuteString(updatedAt, zone: zone),
            topQuotaPercent: meter.map { max(SurfacesCompat.roundToInt($0.usedPercent), 0) },
            topQuotaProvider: meter?.provider,
            topQuotaLabel: meter?.label
        )
    }
}

private func displayedCost(_ value: Double) -> Double {
    value.isFinite ? value : 0.0
}

private func updatedMinuteString(_ updatedAt: String, zone: TimeZone) -> String {
    guard let epochSecond = parseISOInstant(updatedAt) else { return "" }
    let date = Date(timeIntervalSince1970: Double(epochSecond))
    let offsetSeconds = zone.secondsFromGMT(for: date)
    let localEpochSecond = epochSecond + Int64(offsetSeconds)
    let localEpochDay = floorDiv(localEpochSecond, 86_400)
    let secondOfDay = Int(localEpochSecond - localEpochDay * 86_400)
    let hour = secondOfDay / 3600
    let minute = (secondOfDay % 3600) / 60
    let localDate = LocalDate(epochDay: Int(localEpochDay))
    let offsetText = formatZoneOffset(offsetSeconds)
    let zoneId = zone.identifier
    let suffix = zoneId == offsetText ? "" : "[\(zoneId)]"
    return "\(localDate.description)T\(pad2(hour)):\(pad2(minute))\(offsetText)\(suffix)"
}

private func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
    let q = a / b
    let r = a % b
    return r < 0 ? q - 1 : q
}

private func pad2(_ value: Int) -> String {
    value < 10 ? "0\(value)" : String(value)
}

private func formatZoneOffset(_ seconds: Int) -> String {
    if seconds == 0 { return "Z" }
    let sign = seconds < 0 ? "-" : "+"
    let magnitude = abs(seconds)
    let hours = magnitude / 3600
    let minutes = (magnitude % 3600) / 60
    let remSeconds = magnitude % 60
    if remSeconds == 0 {
        return "\(sign)\(pad2(hours)):\(pad2(minutes))"
    }
    return "\(sign)\(pad2(hours)):\(pad2(minutes)):\(pad2(remSeconds))"
}

/// Parses an ISO-8601 instant (`DateTimeFormatter.ISO_INSTANT`), returning whole seconds
/// since 1970-01-01T00:00:00Z, or nil when malformed.
private func parseISOInstant(_ text: String) -> Int64? {
    var parser = InstantParser(bytes: Array(text.utf8))
    guard let year = parser.readYear(),
          parser.consume("-"),
          let month = parser.readDigits(count: 2),
          (1...12).contains(month),
          parser.consume("-"),
          let day = parser.readDigits(count: 2),
          (1...SurfacesCompat.daysInMonth(month, year: year)).contains(day),
          parser.consume("T"),
          let hour = parser.readDigits(count: 2),
          (0...23).contains(hour),
          parser.consume(":"),
          let minute = parser.readDigits(count: 2),
          (0...59).contains(minute),
          parser.consume(":"),
          let second = parser.readDigits(count: 2),
          (0...59).contains(second) else {
        return nil
    }
    if parser.consume(".") {
        var fracDigits = 0
        while let byte = parser.current, byte >= 0x30 && byte <= 0x39 {
            fracDigits += 1
            if fracDigits > 9 { return nil }
            parser.index += 1
        }
        if fracDigits == 0 { return nil }
    }
    let offsetSeconds: Int
    if parser.consume("Z") {
        offsetSeconds = 0
    } else if parser.current == UInt8(ascii: "+") || parser.current == UInt8(ascii: "-") {
        let sign = parser.current == UInt8(ascii: "+") ? 1 : -1
        parser.index += 1
        guard let offsetHours = parser.readDigits(count: 2), (0...18).contains(offsetHours),
              parser.consume(":"),
              let offsetMinutes = parser.readDigits(count: 2), (0...59).contains(offsetMinutes) else {
            return nil
        }
        let offsetSecs: Int
        if parser.consume(":") {
            guard let parsed = parser.readDigits(count: 2), (0...59).contains(parsed) else {
                return nil
            }
            offsetSecs = parsed
        } else {
            offsetSecs = 0
        }
        let total = offsetHours * 3600 + offsetMinutes * 60 + offsetSecs
        guard total <= 18 * 3600 else { return nil }
        offsetSeconds = sign * total
    } else {
        return nil
    }
    guard parser.atEnd else { return nil }
    let epochDay = LocalDate(year: year, month: month, day: day).epochDay
    return Int64(epochDay) * 86_400 + Int64(hour * 3600 + minute * 60 + second - offsetSeconds)
}

private struct InstantParser {
    let bytes: [UInt8]
    var index = 0

    var atEnd: Bool { index == bytes.count }
    var current: UInt8? { index < bytes.count ? bytes[index] : nil }

    mutating func consume(_ ascii: Unicode.Scalar) -> Bool {
        guard current == UInt8(ascii: ascii) else { return false }
        index += 1
        return true
    }

    mutating func readDigits(count: Int) -> Int? {
        var value = 0
        for _ in 0..<count {
            guard let byte = current, byte >= 0x30 && byte <= 0x39 else { return nil }
            value = value * 10 + Int(byte - 0x30)
            index += 1
        }
        return value
    }

    mutating func readYear() -> Int? {
        var sign: Int?
        if current == UInt8(ascii: "+") {
            sign = 1
            index += 1
        } else if current == UInt8(ascii: "-") {
            sign = -1
            index += 1
        }
        let start = index
        var value = 0
        while let byte = current, byte >= 0x30 && byte <= 0x39 {
            if index - start >= 9 { return nil }
            value = value * 10 + Int(byte - 0x30)
            index += 1
        }
        let digits = index - start
        if digits < 4 { return nil }
        if sign == 1 && digits == 4 { return nil }
        if sign == nil && digits > 4 { return nil }
        if sign == -1 && value == 0 { return nil }
        return (sign ?? 1) * value
    }
}

/// Kotlin/Java helpers shared across `Surfaces/`.
enum SurfacesCompat {
    /// Kotlin `Double.roundToInt()`: rounds ties toward +∞ (like Java's `Math.round`) and
    /// saturates to 32-bit signed Int bounds.
    static func roundToInt(_ value: Double) -> Int {
        precondition(!value.isNaN, "Cannot round NaN value.")
        if value >= Double(Int32.max) { return Int(Int32.max) }
        if value <= Double(Int32.min) { return Int(Int32.min) }
        let floored = floor(value)
        let fraction = value - floored
        return Int(fraction >= 0.5 ? floored + 1.0 : floored)
    }

    static func daysInMonth(_ month: Int, year: Int) -> Int {
        switch month {
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }
}
