import Foundation

/// Number formatting shared by the app and its widgets, always in US style.
///
/// The results match the Android app's Java formatting, whose rounding differs from C's
/// `printf`: `String.format("%.1f")` rounds the shortest decimal form of the value half
/// up (1.25 gives "1.3"), and `DecimalFormat` rounds half even with ties judged on the
/// exact binary value.
public enum Format {
    /// `1,234,567`; negative values show as 0.
    public static func groupedTokens(_ value: Int) -> String {
        grouped(String(max(value, 0)))
    }

    /// The grouped count when `fits` accepts it, otherwise the compact form.
    public static func tokensForWidth(_ value: Int, fits: (String) -> Bool) -> String {
        let grouped = groupedTokens(value)
        let compact = compactTokens(value)
        return grouped != compact && fits(grouped) ? grouped : compact
    }

    /// `980`, `1.2K`, `12M`, `3.4B`; negative values show as 0.
    public static func compactTokens(_ value: Int) -> String {
        let n = Double(max(value, 0))
        if n >= 1_000_000_000 { return scaled(n / 1_000_000_000, "B") }
        if n >= 1_000_000 { return scaled(n / 1_000_000, "M") }
        if n >= 1_000 { return scaled(n / 1_000, "K") }
        return String(max(value, 0))
    }

    /// `$12.35`, or four decimals below $10 (`$1.2500`).
    public static func costUsd(_ value: Double) -> String {
        if !value.isFinite { return "$0.00" }
        return "$" + javaFixed(value, abs(value) >= 10 ? 2 : 4)
    }

    /// Grouped cost with one or two decimals (`$10,857.74`, `$47.8`). A `fractionDigits`
    /// other than 1 gives two decimals.
    public static func widgetCost(_ value: Double, fractionDigits: Int) -> String {
        if !value.isFinite { return fractionDigits <= 1 ? "$0.0" : "$0.00" }
        let digits = min(max(fractionDigits, 0), 2) == 1 ? 1 : 2
        return "$" + decimalFormat(value, digits)
    }

    /// A balance in `currency`: `$12.50` for USD or no currency, otherwise `12.5000 CNY`.
    public static func amount(_ value: Double, currency: String?) -> String {
        if !value.isFinite { return "—" }
        let body = javaFixed(value, abs(value) >= 10 ? 2 : 4)
        let code = ModelsCompat.trim(currency ?? "")
        return code.isEmpty || code.uppercased() == "USD" ? "$" + body : "\(body) \(code)"
    }

    private static func scaled(_ value: Double, _ suffix: String) -> String {
        let text = javaFixed(value, value >= 10 ? 0 : 1)
        let trimmed = text.hasSuffix(".0") ? String(text.dropLast(2)) : text
        return trimmed + suffix
    }

    // MARK: - Java-compatible rounding

    /// `String.format(Locale.US, "%.Nf", value)` for a finite value.
    static func javaFixed(_ value: Double, _ fractionDigits: Int) -> String {
        var decimal = ShortestDecimal(abs(value))
        decimal.round(fractionDigits: fractionDigits) { first, _, _ in first >= 5 }
        return (value.sign == .minus ? "-" : "") + decimal.plain(fractionDigits: fractionDigits)
    }

    /// `DecimalFormat("#,##0.0…", US).format(value)` (rounding HALF_EVEN) for a finite value.
    static func decimalFormat(_ value: Double, _ fractionDigits: Int) -> String {
        let magnitude = abs(value)
        var decimal = ShortestDecimal(magnitude)
        var exactTie = false
        decimal.round(fractionDigits: fractionDigits) { first, restNonZero, lastKept in
            if first != 5 || restNonZero { return first > 5 || (first == 5 && restNonZero) }
            exactTie = true
            return lastKept % 2 == 1
        }
        let body: String
        if exactTie {
            // The shortest form ends in exactly 5 at the rounding place. Java then decides on
            // the exact binary value, which is what C's correctly rounded printf does too. Such
            // a value has at most 17 significant digits, so its integer part prints exactly.
            body = String(format: "%.\(fractionDigits)f", magnitude)
        } else {
            body = decimal.plain(fractionDigits: fractionDigits)
        }
        return (value.sign == .minus ? "-" : "") + groupedPlain(body)
    }

    /// Inserts thousands separators into the integer part of `123456.78`.
    private static func groupedPlain(_ plain: String) -> String {
        guard let dot = plain.firstIndex(of: ".") else { return grouped(plain) }
        return grouped(String(plain[..<dot])) + plain[dot...]
    }

    private static func grouped(_ digits: String) -> String {
        var result = ""
        for (offset, character) in digits.enumerated() {
            if offset > 0 && (digits.count - offset) % 3 == 0 { result.append(",") }
            result.append(character)
        }
        return result
    }
}

/// The shortest decimal digits that round-trip a non-negative double (what Java's
/// `Double.toString` and Swift's `description` both produce), with decimal rounding.
private struct ShortestDecimal {
    /// Significant digits without leading zeros; empty means zero.
    private(set) var digits: [UInt8]
    /// How many of `digits` come before the decimal point (may be negative or exceed the count).
    private(set) var pointPosition: Int

    init(_ magnitude: Double) {
        let text = "\(magnitude)".lowercased()
        let parts = text.split(separator: "e", maxSplits: 1)
        let mantissa = parts.first.map(String.init) ?? "0"
        let exponent = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        var digits: [UInt8] = []
        var point: Int?
        for character in mantissa {
            if character == "." {
                point = digits.count
            } else if let value = character.wholeNumberValue {
                digits.append(UInt8(value))
            }
        }
        var position = (point ?? digits.count) + exponent
        while let first = digits.first, first == 0 {
            digits.removeFirst()
            position -= 1
        }
        while let last = digits.last, last == 0 {
            digits.removeLast()
        }
        self.digits = digits
        self.pointPosition = digits.isEmpty ? 0 : position
    }

    /// Rounds to `fractionDigits` decimals. `roundUp` gets the first dropped digit, whether
    /// any later dropped digit is non-zero, and the last kept digit (0 when none is kept).
    mutating func round(fractionDigits: Int, roundUp: (UInt8, Bool, UInt8) -> Bool) {
        let keep = pointPosition + fractionDigits
        guard keep < digits.count else { return }
        if keep < 0 {
            // Even the first digit lies past the first dropped place, which is a zero.
            digits = []
            pointPosition = 0
            return
        }
        let first = digits[keep]
        let restNonZero = digits[(keep + 1)...].contains { $0 != 0 }
        let lastKept = keep > 0 ? digits[keep - 1] : 0
        var kept = Array(digits[..<keep])
        if roundUp(first, restNonZero, lastKept) {
            var index = kept.count - 1
            while index >= 0 && kept[index] == 9 {
                kept[index] = 0
                index -= 1
            }
            if index >= 0 {
                kept[index] += 1
            } else {
                kept.insert(1, at: 0)
                pointPosition += 1
            }
        }
        while let last = kept.last, last == 0 { kept.removeLast() }
        digits = kept
        if digits.isEmpty { pointPosition = 0 }
    }

    /// Plain notation with exactly `fractionDigits` decimals, e.g. `1234.50`.
    func plain(fractionDigits: Int) -> String {
        func digit(at index: Int) -> Character {
            index >= 0 && index < digits.count ? Character(String(digits[index])) : "0"
        }
        var text = ""
        if pointPosition <= 0 {
            text = "0"
        } else {
            for index in 0..<pointPosition { text.append(digit(at: index)) }
        }
        if fractionDigits > 0 {
            text.append(".")
            for offset in 0..<fractionDigits { text.append(digit(at: pointPosition + offset)) }
        }
        return text
    }
}
