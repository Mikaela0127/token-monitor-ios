import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../FormatTest.kt, plus the Java rounding the port must keep.
@Suite struct FormatTests {
    @Test func groupedTokensWinWhenTheContainerFits() {
        #expect(Format.tokensForWidth(1_234_567) { _ in true } == "1,234,567")
    }

    @Test func compactTokensAreUsedWhenGroupedDoesNotFit() {
        #expect(Format.tokensForWidth(1_234_567) { $0.count < 8 } == "1.2M")
    }

    @Test func smallCountsStayExact() {
        #expect(Format.tokensForWidth(980) { _ in false } == "980")
    }

    @Test func widgetCostGroupsThousands() {
        #expect(Format.widgetCost(10857.74, fractionDigits: 2) == "$10,857.74")
        #expect(Format.widgetCost(47.83, fractionDigits: 1) == "$47.8")
    }

    // MARK: Behaviour of the Java formatting (not in the Android tests)

    @Test func groupedAndCompactTokensClampNegativesAndScale() {
        #expect(Format.groupedTokens(-5) == "0")
        #expect(Format.groupedTokens(999) == "999")
        #expect(Format.groupedTokens(1000) == "1,000")
        #expect(Format.compactTokens(-5) == "0")
        #expect(Format.compactTokens(1_000) == "1K")
        #expect(Format.compactTokens(12_345) == "12K")
        #expect(Format.compactTokens(42_000_000_000) == "42B")
        #expect(Format.tokensForWidth(500) { _ in true } == "500")
    }

    @Test func percentFFormattingRoundsTheShortestFormHalfUp() {
        // Java's %.1f gives 1.3 for 1.25 and 10.0 for 9.95; C's printf gives 1.2 and 9.9.
        #expect(Format.compactTokens(1_250) == "1.3K")
        #expect(Format.compactTokens(9_950) == "10K")
        #expect(Format.compactTokens(999_500) == "1000K")
        #expect(Format.costUsd(12.345) == "$12.35")
        #expect(Format.costUsd(1.25) == "$1.2500")
        #expect(Format.costUsd(0.00005) == "$0.0001")
        #expect(Format.costUsd(0.00004) == "$0.0000")
        #expect(Format.costUsd(-0.00001) == "$-0.0000")
        #expect(Format.costUsd(.nan) == "$0.00")
        #expect(Format.costUsd(1e20) == "$100000000000000000000.00")
    }

    @Test func widgetCostRoundsHalfEvenOnTheExactValue() {
        #expect(Format.widgetCost(0.125, fractionDigits: 2) == "$0.12")
        #expect(Format.widgetCost(0.375, fractionDigits: 2) == "$0.38")
        // 1.015 is stored as 1.01499999…, so it rounds down.
        #expect(Format.widgetCost(1.015, fractionDigits: 2) == "$1.01")
        #expect(Format.widgetCost(1234567.891, fractionDigits: 0) == "$1,234,567.89")
        #expect(Format.widgetCost(-1234.5, fractionDigits: 1) == "$-1,234.5")
        #expect(Format.widgetCost(.infinity, fractionDigits: 1) == "$0.0")
        #expect(Format.widgetCost(.infinity, fractionDigits: 2) == "$0.00")
        #expect(Format.widgetCost(.nan, fractionDigits: 0) == "$0.0")
    }

    @Test func amountShowsTheCurrency() {
        #expect(Format.amount(12.5, currency: "CNY") == "12.50 CNY")
        #expect(Format.amount(2.5, currency: " usd ") == "$2.5000")
        #expect(Format.amount(2.5, currency: nil) == "$2.5000")
        #expect(Format.amount(2.5, currency: "  ") == "$2.5000")
        #expect(Format.amount(.infinity, currency: "USD") == "—")
    }
}
