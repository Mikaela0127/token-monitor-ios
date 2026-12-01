import Foundation

/// A calendar day in the proleptic ISO calendar, like `java.time.LocalDate`. The stats
/// parser lays out the week, the last 30 days and the last 12 months relative to one.
public struct LocalDate: Hashable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Creates a date. The month must be 1...12 and the day must exist in that month.
    public init(year: Int, month: Int, day: Int) {
        precondition((1...12).contains(month), "month out of range")
        precondition(day >= 1 && day <= LocalDate.length(ofMonth: month, year: year), "day out of range")
        self.year = year
        self.month = month
        self.day = day
    }

    /// Today in `timeZone` (the device's zone by default), like `LocalDate.now(zone)`.
    public static func today(in timeZone: TimeZone = .current, now: Date = Date()) -> LocalDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return LocalDate(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Days since 1970-01-01.
    public var epochDay: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shiftedMonth = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    public init(epochDay: Int) {
        let z = epochDay + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        self.init(year: yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month: month, day: day)
    }

    public func minusDays(_ days: Int) -> LocalDate {
        LocalDate(epochDay: epochDay - days)
    }

    /// `yyyy-MM-dd`, formatted like `LocalDate.toString()`.
    public var description: String {
        let yearText: String
        if abs(year) < 1000 {
            yearText = (year < 0 ? "-" : "") + LocalDate.pad(abs(year), 4)
        } else {
            yearText = (year > 9999 ? "+" : "") + String(year)
        }
        return "\(yearText)-\(LocalDate.pad(month, 2))-\(LocalDate.pad(day, 2))"
    }

    /// `yyyy-MM` of the month `months` before this date's month, like
    /// `YearMonth.from(date).minusMonths(months).toString()`.
    func yearMonthKey(minusMonths months: Int) -> String {
        let total = year * 12 + (month - 1) - months
        let y = total >= 0 ? total / 12 : (total - 11) / 12
        let m = total - y * 12 + 1
        let yearText = abs(y) < 1000 ? (y < 0 ? "-" : "") + LocalDate.pad(abs(y), 4) : String(y)
        return "\(yearText)-\(LocalDate.pad(m, 2))"
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }

    private static func length(ofMonth month: Int, year: Int) -> Int {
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
