import Foundation
import SwiftUI
import TokenMonitorCore
import UIKit
import WidgetKit

/// Home- and lock-screen widget layouts ported from Android's `Widgets.kt`.
struct UsageWidgetView: View {
    let snapshot: StatsSnapshot?

    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetContentMargins) private var contentMargins

    private var isLockScreen: Bool {
        family == .accessoryRectangular || family == .accessoryCircular
    }

    var body: some View {
        let palette = WidgetPalette.resolve(colorScheme)

        content(palette: palette)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: family == .accessoryCircular ? .center : .leading)
            .containerBackground(for: .widget) {
                widgetBackground
            }
    }

    @ViewBuilder
    private var widgetBackground: some View {
        switch family {
        case .accessoryCircular:
            AccessoryWidgetBackground()
        case .accessoryRectangular:
            Color.clear
        default:
            Color(uiColor: .systemBackground)
        }
    }

    @ViewBuilder
    private func content(palette: WidgetPalette) -> some View {
        if let snapshot {
            switch family {
            case .systemSmall:
                SquareContent(snapshot: snapshot, palette: palette, contentMargins: contentMargins)
            case .systemMedium:
                WideContent(snapshot: snapshot, palette: palette, contentMargins: contentMargins)
            case .accessoryRectangular:
                StripContent(snapshot: snapshot)
            case .accessoryCircular:
                CircleContent(snapshot: snapshot)
            default:
                SquareContent(snapshot: snapshot, palette: palette, contentMargins: contentMargins)
            }
        } else {
            emptyState(palette: palette)
        }
    }

    @ViewBuilder
    private func emptyState(palette: WidgetPalette) -> some View {
        let key: LocalizedStringKey = isLockScreen ? "widget_connect_short" : "widget_connect"
        if isLockScreen {
            Text(key)
                .font(.system(size: family == .accessoryCircular ? 11 : 12, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(family == .accessoryCircular ? .center : .leading)
                .lineLimit(3)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, family == .accessoryCircular ? 4 : 0)
        } else {
            Text(key)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.secondary)
                .lineLimit(3)
                .padding(homeInset(target: 14, margins: contentMargins))
        }
    }
}

// MARK: - Home-screen palette

private struct WidgetPalette: Sendable, Equatable {
    let primary: Color
    let secondary: Color
    let accent: Color
    let bar: Color
    let warn: Color

    static let light = WidgetPalette(
        primary: Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 1),
        secondary: Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 0.4),
        accent: Color(.sRGB, red: 0x15 / 255.0, green: 0x80 / 255.0, blue: 0x3D / 255.0, opacity: 1),
        bar: Color(.sRGB, red: 0x3B / 255.0, green: 0x82 / 255.0, blue: 0xF6 / 255.0, opacity: 1),
        warn: Color(.sRGB, red: 0xB4 / 255.0, green: 0x53 / 255.0, blue: 0x09 / 255.0, opacity: 1)
    )

    static let dark = WidgetPalette(
        primary: Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 1),
        secondary: Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 0.4),
        accent: Color(.sRGB, red: 0x22 / 255.0, green: 0xC5 / 255.0, blue: 0x5E / 255.0, opacity: 1),
        bar: Color(.sRGB, red: 0x7E / 255.0, green: 0xB6 / 255.0, blue: 0xF0 / 255.0, opacity: 1),
        warn: Color(.sRGB, red: 0xFB / 255.0, green: 0xBF / 255.0, blue: 0x24 / 255.0, opacity: 1)
    )

    static func resolve(_ colorScheme: ColorScheme) -> WidgetPalette {
        colorScheme == .dark ? .dark : .light
    }
}

// MARK: - Family layouts

/// `.systemSmall` — port of Android `SquareContent`.
private struct SquareContent: View {
    let snapshot: StatsSnapshot
    let palette: WidgetPalette
    let contentMargins: EdgeInsets

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 48)
            let hasWeekBars = snapshot.week.contains { $0.tokens != nil }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 4) {
                    Text("today_tokens_heading")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    SyncMark(snapshot: snapshot, showTime: false, showLabel: false, palette: palette, fontSize: 11)
                }

                FittedTokenText(
                    value: snapshot.today.totalTokens,
                    fontSize: 28,
                    maxWidth: width,
                    color: palette.primary
                )

                Text(verbatim: widgetLocalizedFormat("widget_estimate", Format.widgetCost(snapshot.today.costUsd, fractionDigits: 2)))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if !snapshot.week.isEmpty {
                    Spacer().frame(height: 8)
                    if hasWeekBars {
                        WeekChart(week: snapshot.week, color: palette.bar)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                    }
                    Spacer().frame(height: 4)
                    HStack(alignment: .center, spacing: 4) {
                        Text("week_trend")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let clock = clockText(snapshot.updatedAt) {
                            Text(verbatim: clock)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(homeInset(target: 14, margins: contentMargins))
    }
}

/// `.systemMedium` — port of Android `WideContent`.
private struct WideContent: View {
    let snapshot: StatsSnapshot
    let palette: WidgetPalette
    let contentMargins: EdgeInsets

    var body: some View {
        let model = snapshot.today.models.first { $0.tokens > 0 }
        let tool = snapshot.today.clients.first { $0.tokens > 0 }
        let hasDimensions = model != nil || tool != nil
        let hasWeekBars = snapshot.week.contains { $0.tokens != nil }
        // Reclaim a few points from WidgetKit's default 16pt top/bottom margin when both
        // metric rows and the 7-day chart are shown so nothing clips on compact phones.
        let verticalTarget: CGFloat = hasDimensions ? 10 : 14

        GeometryReader { proxy in
            let columnWidth = max((proxy.size.width - 12) / 2, 48)
            let metrics = WideMetrics.resolve(
                availableHeight: proxy.size.height,
                hasDimensions: hasDimensions
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 4) {
                    Text(verbatim: "●")
                        .font(.system(size: 8))
                        .foregroundStyle(palette.accent)
                    Text("widget_brand")
                        .font(.system(size: metrics.smallSize, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    SyncMark(
                        snapshot: snapshot,
                        showTime: true,
                        showLabel: true,
                        palette: palette,
                        fontSize: metrics.smallSize
                    )
                }

                Spacer().frame(height: metrics.rowGap)

                HStack(alignment: .top, spacing: 12) {
                    PeriodBlock(
                        labelKey: "today_spend",
                        tokens: snapshot.today.totalTokens,
                        costUsd: snapshot.today.costUsd,
                        columnWidth: columnWidth,
                        palette: palette,
                        metrics: metrics
                    )
                    PeriodBlock(
                        labelKey: "month_total",
                        tokens: snapshot.month.totalTokens,
                        costUsd: snapshot.month.costUsd,
                        columnWidth: columnWidth,
                        palette: palette,
                        metrics: metrics
                    )
                }

                if hasDimensions {
                    Spacer().frame(height: metrics.rowGap)
                    HStack(alignment: .top, spacing: 12) {
                        if let model {
                            DimensionBlock(
                                labelKey: "nav_models",
                                entry: model,
                                total: snapshot.today.totalTokens,
                                isModel: true,
                                columnWidth: columnWidth,
                                palette: palette,
                                metrics: metrics
                            )
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity, maxHeight: 0)
                        }
                        if let tool {
                            DimensionBlock(
                                labelKey: "nav_tools",
                                entry: tool,
                                total: snapshot.today.totalTokens,
                                isModel: false,
                                columnWidth: columnWidth,
                                palette: palette,
                                metrics: metrics
                            )
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity, maxHeight: 0)
                        }
                    }
                }

                Spacer().frame(height: metrics.rowGap)

                HStack(alignment: .center, spacing: 8) {
                    if !snapshot.week.isEmpty && hasWeekBars {
                        WeekChart(week: snapshot.week, color: palette.bar)
                            .frame(width: columnWidth, height: metrics.chartHeight)
                    }
                    Spacer(minLength: 4)
                    Text("data_overview")
                        .font(.system(size: metrics.smallSize, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(homeInset(horizontal: 14, vertical: verticalTarget, margins: contentMargins))
    }
}

private struct WideMetrics {
    let labelSize: CGFloat
    let smallSize: CGFloat
    let periodTokenSize: CGFloat
    let dimensionTokenSize: CGFloat
    let innerSpacing: CGFloat
    let rowGap: CGFloat
    let chartHeight: CGFloat

    static func resolve(availableHeight: CGFloat, hasDimensions: Bool) -> WideMetrics {
        if !hasDimensions || availableHeight >= 174 {
            return WideMetrics(
                labelSize: 12,
                smallSize: 11,
                periodTokenSize: 26,
                dimensionTokenSize: 22,
                innerSpacing: 0,
                rowGap: 8,
                chartHeight: 28
            )
        }
        // Preserve the 28pt 7-day chart whenever height allows, scaling vertical gaps and
        // text proportions gently to fit `.systemMedium` on every iPhone screen size.
        let chartHeight: CGFloat = availableHeight >= 134 ? 28 : max(20, availableHeight - 106)
        let rowGap: CGFloat = availableHeight >= 146 ? 4 : 2.5
        let budget = availableHeight - chartHeight - rowGap * 3
        let scale = min(1.0, max(0.74, budget / 126.0))
        let textScale = min(1.0, max(0.82, scale + 0.05))
        return WideMetrics(
            labelSize: (12 * textScale).rounded(.down),
            smallSize: max(9.5, (11 * textScale * 2).rounded() / 2),
            periodTokenSize: max(18, (26 * scale).rounded()),
            dimensionTokenSize: max(16, (22 * scale).rounded()),
            innerSpacing: -1.5,
            rowGap: rowGap,
            chartHeight: chartHeight
        )
    }
}

private struct PeriodBlock: View {
    let labelKey: LocalizedStringKey
    let tokens: Int
    let costUsd: Double
    let columnWidth: CGFloat
    let palette: WidgetPalette
    let metrics: WideMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.innerSpacing) {
            Text(labelKey)
                .font(.system(size: metrics.labelSize, weight: .medium))
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
            FittedTokenText(
                value: tokens,
                fontSize: metrics.periodTokenSize,
                maxWidth: columnWidth,
                color: palette.primary
            )
            Text(verbatim: widgetLocalizedFormat("widget_estimate", Format.widgetCost(costUsd, fractionDigits: 2)))
                .font(.system(size: metrics.labelSize, weight: .medium))
                .foregroundStyle(palette.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DimensionBlock: View {
    let labelKey: LocalizedStringKey
    let entry: ClientUsage
    let total: Int
    let isModel: Bool
    let columnWidth: CGFloat
    let palette: WidgetPalette
    let metrics: WideMetrics

    private var sharePercent: Int {
        guard total > 0 else { return 0 }
        let ratio = (Double(entry.tokens) / Double(total)) * 100.0
        guard ratio.isFinite else { return 0 }
        return min(max(Int(ratio.rounded(.toNearestOrAwayFromZero)), 0), 100)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.innerSpacing) {
            Text(labelKey)
                .font(.system(size: metrics.labelSize, weight: .medium))
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
            FittedTokenText(
                value: entry.tokens,
                fontSize: metrics.dimensionTokenSize,
                maxWidth: columnWidth,
                color: palette.primary
            )
            Text(verbatim: widgetLocalizedFormat("share_line", entryName(entry.id, isModel: isModel), Int64(sharePercent)))
                .font(.system(size: metrics.smallSize, weight: .medium))
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `.accessoryRectangular` — port of Android `StripContent`, tinted by the system on the Lock Screen.
private struct StripContent: View {
    let snapshot: StatsSnapshot

    var body: some View {
        let cost = Format.widgetCost(snapshot.today.costUsd, fractionDigits: 2)
        let stale = snapshot.anyDeviceStale

        GeometryReader { proxy in
            let costWidth = measureSystemWidth(cost, size: 12, weight: .medium)
            let tokenWidth = max(proxy.size.width - costWidth - 8, 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 4) {
                    Text("today_spend")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(verbatim: "●")
                        .font(.system(size: 8))
                        .foregroundStyle(stale ? HierarchicalShapeStyle.secondary : HierarchicalShapeStyle.primary)
                        .widgetAccentable(!stale)
                }

                HStack(alignment: .center, spacing: 6) {
                    FittedLockScreenTokenText(
                        value: snapshot.today.totalTokens,
                        fontSize: 22,
                        maxWidth: tokenWidth
                    )
                    Spacer(minLength: 4)
                    Text(verbatim: cost)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .widgetAccentable()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// `.accessoryCircular` — simplified `NarrowContent` fitted into a Lock Screen circle.
private struct CircleContent: View {
    let snapshot: StatsSnapshot

    var body: some View {
        VStack(spacing: 1) {
            Text("today")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(verbatim: Format.compactTokens(snapshot.today.totalTokens))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Shared subviews and helpers

private struct SyncMark: View {
    let snapshot: StatsSnapshot
    let showTime: Bool
    let showLabel: Bool
    let palette: WidgetPalette
    let fontSize: CGFloat

    var body: some View {
        let stale = snapshot.anyDeviceStale
        let clock = clockText(snapshot.updatedAt)
        let statusKey: LocalizedStringKey = stale ? "stale" : "synced_at"

        HStack(alignment: .center, spacing: 4) {
            Text(verbatim: "●")
                .font(.system(size: 8))
                .foregroundStyle(stale ? palette.warn : palette.accent)
            if showTime, let clock {
                Text(verbatim: clock)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }
            if showLabel {
                Text(statusKey)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(stale ? palette.warn : palette.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct FittedTokenText: View {
    let value: Int
    let fontSize: CGFloat
    let maxWidth: CGFloat
    let color: Color

    var body: some View {
        Text(verbatim: fittedTokenString(value, fontSize: fontSize, maxWidth: maxWidth))
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

private struct FittedLockScreenTokenText: View {
    let value: Int
    let fontSize: CGFloat
    let maxWidth: CGFloat

    var body: some View {
        Text(verbatim: fittedTokenString(value, fontSize: fontSize, maxWidth: maxWidth))
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// 7-day bar chart matching Android's `weekBitmap`: 55% bar width per slot, fully rounded,
/// 8% height stub for zero days, and omitted for nil days.
private struct WeekChart: View {
    let week: [DayUsage]
    let color: Color

    var body: some View {
        WeekBarsShape(week: week)
            .fill(color)
            .accessibilityHidden(true)
    }
}

private struct WeekBarsShape: Shape {
    let week: [DayUsage]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !week.isEmpty, rect.width > 0, rect.height > 0 else { return path }
        let peak = max(week.compactMap(\.tokens).max() ?? 0, 1)
        let slot = rect.width / CGFloat(week.count)
        let barWidth = slot * 0.55
        let stub = rect.height * 0.08

        for (index, day) in week.enumerated() {
            guard let rawTokens = day.tokens else { continue }
            let tokens = max(rawTokens, 0)
            let fraction = CGFloat(tokens) / CGFloat(peak)
            let barHeight = tokens == 0 ? stub : max(rect.height * fraction, stub)
            let left = rect.minX + CGFloat(index) * slot + (slot - barWidth) / 2
            let barRect = CGRect(x: left, y: rect.maxY - barHeight, width: barWidth, height: barHeight)
            let radius = min(barWidth, barHeight) / 2
            path.addRoundedRect(in: barRect, cornerSize: CGSize(width: radius, height: radius))
        }
        return path
    }
}

@MainActor
private func fittedTokenString(_ value: Int, fontSize: CGFloat, maxWidth: CGFloat) -> String {
    guard maxWidth > 0 else { return Format.compactTokens(value) }
    let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
    let attributes: [NSAttributedString.Key: Any] = [.font: font]
    return Format.tokensForWidth(value) { candidate in
        (candidate as NSString).size(withAttributes: attributes).width <= maxWidth
    }
}

@MainActor
private func measureSystemWidth(_ text: String, size: CGFloat, weight: UIFont.Weight) -> CGFloat {
    let font = UIFont.systemFont(ofSize: size, weight: weight)
    return (text as NSString).size(withAttributes: [.font: font]).width
}

private func homeInset(target: CGFloat, margins: EdgeInsets) -> EdgeInsets {
    homeInset(horizontal: target, vertical: target, margins: margins)
}

private func homeInset(horizontal: CGFloat, vertical: CGFloat, margins: EdgeInsets) -> EdgeInsets {
    EdgeInsets(
        top: vertical - margins.top,
        leading: horizontal - margins.leading,
        bottom: vertical - margins.bottom,
        trailing: horizontal - margins.trailing
    )
}

private func entryName(_ id: String, isModel: Bool) -> String {
    if id == unattributedId {
        return String(localized: "unattributed")
    }
    if isModel {
        return id
    }
    guard let first = id.first else { return id }
    let lead = first.isLowercase ? String(first).localizedCapitalized : String(first)
    return lead + id.dropFirst()
}

private func widgetLocalizedFormat(_ key: String, _ arguments: CVarArg...) -> String {
    let format = String(localized: String.LocalizationValue(key))
    return String(format: format, locale: .current, arguments: arguments)
}

private func clockText(_ iso: String) -> String? {
    guard !iso.isEmpty else { return nil }
    let withFractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    let plain = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
    guard let date = (try? withFractional.parse(iso)) ?? (try? plain.parse(iso)) else {
        return nil
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    guard let hour = parts.hour, let minute = parts.minute else { return nil }
    return String(format: "%02d:%02d", hour, minute)
}

// MARK: - Previews

#Preview("Today", as: .systemSmall) {
    TodayWidget()
} timeline: {
    UsageEntry(date: .now, snapshot: WidgetSample.snapshot)
    UsageEntry(date: .now, snapshot: nil)
}

#Preview("Overview", as: .systemMedium) {
    OverviewWidget()
} timeline: {
    UsageEntry(date: .now, snapshot: WidgetSample.snapshot)
    UsageEntry(date: .now, snapshot: nil)
}

#Preview("Strip", as: .accessoryRectangular) {
    StripWidget()
} timeline: {
    UsageEntry(date: .now, snapshot: WidgetSample.snapshot)
    UsageEntry(date: .now, snapshot: nil)
}

#Preview("Circle", as: .accessoryCircular) {
    CircleWidget()
} timeline: {
    UsageEntry(date: .now, snapshot: WidgetSample.snapshot)
    UsageEntry(date: .now, snapshot: nil)
}
