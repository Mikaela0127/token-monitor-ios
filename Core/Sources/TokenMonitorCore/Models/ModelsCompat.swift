import Foundation

/// Kotlin standard-library behaviour the Android core relies on, reproduced exactly.
///
/// Kotlin strings are UTF-16 and compare by code unit, while Swift strings compare by
/// grapheme cluster and canonical equivalence. Where the two can disagree, these helpers
/// follow Kotlin, so the port gives the same results as the Android app.
enum ModelsCompat {
    /// Kotlin `String.take(n)`: the first `n` UTF-16 code units.
    static func take(_ text: String, _ count: Int) -> String {
        let units = text.utf16
        if units.count <= count { return text }
        return String(decoding: Array(units.prefix(count)), as: UTF16.self)
    }

    /// Kotlin `Char.isWhitespace()` for one UTF-16 code unit.
    static func isWhitespace(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x09...0x0D, 0x1C...0x1F: return true
        default: break
        }
        guard let scalar = Unicode.Scalar(UInt32(unit)) else { return false }
        switch scalar.properties.generalCategory {
        case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
        default: return false
        }
    }

    /// Kotlin `CharSequence.isBlank()`.
    static func isBlank(_ text: String) -> Bool {
        text.utf16.allSatisfy(isWhitespace)
    }

    /// Kotlin `ifBlank { fallback }`.
    static func ifBlank(_ text: String, _ fallback: @autoclosure () -> String) -> String {
        isBlank(text) ? fallback() : text
    }

    /// Kotlin `String.trim()`.
    static func trim(_ text: String) -> String {
        let units = Array(text.utf16)
        guard let first = units.firstIndex(where: { !isWhitespace($0) }),
              let last = units.lastIndex(where: { !isWhitespace($0) }) else { return "" }
        return String(decoding: units[first...last], as: UTF16.self)
    }

    /// Kotlin `String.compareTo` (UTF-16 code unit order) as a less-than predicate.
    static func less(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf16.lexicographicallyPrecedes(rhs.utf16)
    }

    /// Kotlin `String.equals(other, ignoreCase = true)` (Java `equalsIgnoreCase`) against an
    /// ASCII-lowercase `target`: code units match when equal or when Java's simple case
    /// mapping folds them together. Besides `A`–`Z`, four non-ASCII units fold to an ASCII
    /// letter: U+017F (long s) to `s`, U+0130 and U+0131 (dotted and dotless I) to `i`, and
    /// U+212A (Kelvin sign) to `k`.
    static func equalsIgnoreCase(_ text: String, _ target: String) -> Bool {
        let units = Array(text.utf16)
        let expected = Array(target.utf16)
        guard units.count == expected.count else { return false }
        for (unit, want) in zip(units, expected) {
            if unit == want { continue }
            if (0x41...0x5A).contains(unit) && unit + 0x20 == want { continue }
            switch (unit, want) {
            case (0x017F, 0x73), (0x0130, 0x69), (0x0131, 0x69), (0x212A, 0x6B): continue
            default: return false
            }
        }
        return true
    }

    /// Kotlin `Double.compareTo` (Java `Double.compare`) as a greater-than predicate: unlike
    /// `>`, it orders -0.0 below 0.0 and NaN above everything.
    static func greater(_ lhs: Double, _ rhs: Double) -> Bool {
        if lhs.isNaN || rhs.isNaN { return lhs.isNaN && !rhs.isNaN }
        if lhs == rhs { return lhs.sign == .plus && rhs.sign == .minus }
        return lhs > rhs
    }

    /// Kotlin `Double.toLong()`: truncates toward zero, saturates, and maps NaN to 0.
    static func toLong(_ value: Double) -> Int {
        if value.isNaN { return 0 }
        if value >= 9_223_372_036_854_775_807.0 { return Int.max }
        if value <= -9_223_372_036_854_775_808.0 { return Int.min }
        return Int(value)
    }

    /// Kotlin `Long.toInt()`: keeps the low 32 bits.
    static func toInt32(_ value: Int) -> Int {
        Int(Int32(truncatingIfNeeded: value))
    }

    /// Matches `\d{4}-\d{2}-\d{2}` exactly (Java's `\d` is ASCII only).
    static func isDayKey(_ text: String) -> Bool {
        matchesDigitPattern(text, "dddd-dd-dd")
    }

    /// Matches `\d{4}-\d{2}` exactly.
    static func isMonthKey(_ text: String) -> Bool {
        matchesDigitPattern(text, "dddd-dd")
    }

    private static func matchesDigitPattern(_ text: String, _ pattern: String) -> Bool {
        let units = Array(text.utf16)
        let shape = Array(pattern.utf16)
        guard units.count == shape.count else { return false }
        for (unit, expected) in zip(units, shape) {
            if expected == UInt16(UInt8(ascii: "d")) {
                guard unit >= 0x30 && unit <= 0x39 else { return false }
            } else if unit != expected {
                return false
            }
        }
        return true
    }

    /// Kotlin's sorts are stable; Swift's `sorted(by:)` does not promise to be.
    static func stableSorted<T>(_ items: [T], by areInIncreasingOrder: (T, T) -> Bool) -> [T] {
        items.enumerated().sorted { lhs, rhs in
            if areInIncreasingOrder(lhs.element, rhs.element) { return true }
            if areInIncreasingOrder(rhs.element, lhs.element) { return false }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Kotlin `Iterable.distinct()`: first occurrence wins, order kept.
    static func distinct(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    /// Kotlin `Iterable<Long>.sum()`, which wraps on overflow instead of trapping.
    static func wrappingSum<S: Sequence>(_ values: S) -> Int where S.Element == Int {
        values.reduce(0, &+)
    }

    /// Kotlin `String.replace(oldChar, newChar)` for several characters, by Unicode scalar.
    static func replacingScalars(_ text: String, _ targets: Set<Unicode.Scalar>, with replacement: Unicode.Scalar) -> String {
        var view = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            view.append(targets.contains(scalar) ? replacement : scalar)
        }
        return String(view)
    }
}
