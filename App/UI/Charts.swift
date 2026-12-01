import SwiftUI
import TokenMonitorCore

/// One bar entry for `ValueBars`, matching Android's `ChartBar`.
struct ChartBar: Sendable, Hashable {
    let value: Double?
    let caption: String

    init(value: Double?, caption: String) {
        self.value = value
        self.caption = caption
    }
}

/// Interactive bar chart with tap and horizontal scrub readout, ported from Android's `ValueBars`.
struct ValueBars: View {
    let bars: [ChartBar]
    let money: Bool
    let showAxis: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: Int
    @State private var hapticTrigger = 0
    @State private var isScrubbing = false
    @State private var verticalRejected = false

    private struct ResetKey: Equatable {
        let count: Int
        let firstCaption: String?
        let lastCaption: String?
        let money: Bool
    }

    init(bars: [ChartBar], money: Bool = false, showAxis: Bool = false) {
        self.bars = bars
        self.money = money
        self.showAxis = showAxis
        let initial = bars.lastIndex(where: { ($0.value ?? 0) > 0 }) ?? 0
        self._selected = State(initialValue: initial)
    }

    private var resetKey: ResetKey {
        ResetKey(
            count: bars.count,
            firstCaption: bars.first?.caption,
            lastCaption: bars.last?.caption,
            money: money
        )
    }

    private var peak: Double {
        let maxFinite = bars.compactMap(\.value).filter(\.isFinite).max() ?? 0
        return maxFinite > 0 ? maxFinite : 1
    }

    private var safeSelectedIndex: Int {
        guard !bars.isEmpty else { return 0 }
        return min(max(selected, 0), bars.count - 1)
    }

    private func readout(for bar: ChartBar) -> String {
        guard let amount = bar.value, amount.isFinite else { return "—" }
        if money {
            return Format.costUsd(amount)
        }
        let clamped = min(max(amount, 0), Double(Int.max))
        return Format.compactTokens(Int(clamped))
    }

    private func barFraction(for bar: ChartBar) -> CGFloat {
        guard let amount = bar.value, amount.isFinite else { return 0 }
        if amount <= 0 { return 0.06 }
        return CGFloat(min(max(amount / peak, 0.08), 1.0))
    }

    private func select(at x: CGFloat, width: CGFloat) {
        guard !bars.isEmpty, width > 0 else { return }
        let raw = Int((x / width) * CGFloat(bars.count))
        let next = min(max(raw, 0), bars.count - 1)
        guard next != selected else { return }
        selected = next
        hapticTrigger += 1
    }

    var body: some View {
        if !bars.isEmpty {
            let palette = TokenPalette.resolve(colorScheme)
            let activeIndex = safeSelectedIndex
            let current = bars[activeIndex]

            VStack(spacing: TokenSpacing.md) {
                HStack(alignment: .center, spacing: TokenSpacing.md) {
                    Text(verbatim: current.caption)
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    RollingText(
                        text: readout(for: current),
                        style: .bodyMedium.with(weight: .semibold),
                        color: palette.metricNumber
                    )
                }

                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { index, bar in
                        let isSelected = index == activeIndex
                        let fraction = barFraction(for: bar)
                        let fill: Color = {
                            if isSelected { return palette.chartPrimary }
                            if (bar.value ?? 0) <= 0 { return palette.progressTrack }
                            return palette.chartPrimary.opacity(0.38)
                        }()

                        VStack(spacing: 2) {
                            GeometryReader { proxy in
                                if bar.value != nil {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(fill)
                                        .frame(height: max(1, proxy.size.height * fraction))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                        .animation(Motion.tween(Motion.meterDuration, reduceMotion: reduceMotion), value: fraction)
                                }
                            }
                            .padding(.horizontal, 1)

                            if showAxis {
                                Text(verbatim: bar.caption)
                                    .tokenFont(.bodySmall.with(weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? palette.onSurface : palette.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: showAxis ? 112 : 88)
                .overlay {
                    GeometryReader { proxy in
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { location in
                                select(at: location.x, width: proxy.size.width)
                            }
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 10, coordinateSpace: .local)
                                    .onChanged { value in
                                        if !isScrubbing && !verticalRejected {
                                            let dx = abs(value.translation.width)
                                            let dy = abs(value.translation.height)
                                            if dy > 10 && dy > dx {
                                                verticalRejected = true
                                            } else if dx > 10 {
                                                isScrubbing = true
                                            }
                                        }
                                        if isScrubbing {
                                            select(at: value.location.x, width: proxy.size.width)
                                        }
                                    }
                                    .onEnded { _ in
                                        isScrubbing = false
                                        verticalRejected = false
                                    }
                            )
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: hapticTrigger)
            .onChange(of: resetKey) { _, _ in
                selected = bars.lastIndex(where: { ($0.value ?? 0) > 0 }) ?? 0
            }
        }
    }
}

/// Start / end label pair beneath a chart, ported from Android's `RangeCaption`.
struct RangeCaption: View {
    let start: String
    let end: String

    @Environment(\.colorScheme) private var colorScheme

    init(start: String, end: String) {
        self.start = start
        self.end = end
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        HStack {
            Text(verbatim: start)
                .tokenFont(.bodySmall)
                .foregroundStyle(palette.onSurfaceVariant)
            Spacer()
            Text(verbatim: end)
                .tokenFont(.bodySmall)
                .foregroundStyle(palette.onSurfaceVariant)
        }
    }
}

/// Proportional 6pt pill progress bar ported from Android's `ShareBar`.
struct ShareFractionBar: View {
    let tokens: Int
    let total: Int

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(tokens: Int, total: Int) {
        self.tokens = tokens
        self.total = total
    }

    private var fraction: CGFloat {
        guard total > 0 else { return 0 }
        return CGFloat(min(max(Double(tokens) / Double(total), 0), 1))
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        Capsule()
            .fill(palette.progressTrack)
            .frame(maxWidth: .infinity)
            .frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(palette.chartPrimary)
                        .frame(width: proxy.size.width * fraction)
                        .animation(Motion.tween(Motion.meterDuration, reduceMotion: reduceMotion), value: fraction)
                }
            }
            .clipShape(Capsule())
    }
}

/// 2×4 summary grid for usage history, ported from Android's `HistoryCards`.
struct HistoryCards: View {
    let summary: HistorySummary

    @Environment(\.colorScheme) private var colorScheme

    init(summary: HistorySummary) {
        self.summary = summary
    }

    private enum CardMetric {
        case tokens(Int)
        case line(String, prose: Bool)
    }

    private struct CardEntry: Identifiable {
        let id: String
        let titleKey: LocalizedStringKey
        let metric: CardMetric
    }

    private var rows: [[CardEntry]] {
        let trimmedModel = summary.favoriteModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let cards: [CardEntry] = [
            CardEntry(id: "total_tokens", titleKey: "stat_total_tokens", metric: .tokens(summary.totalTokens)),
            CardEntry(id: "total_cost", titleKey: "stat_total_cost", metric: .line(Format.costUsd(summary.costUsd), prose: false)),
            CardEntry(id: "active_days", titleKey: "stat_active_days", metric: .line(Format.groupedTokens(summary.activeDays), prose: false)),
            CardEntry(id: "streak", titleKey: "stat_streak", metric: .line(Format.groupedTokens(summary.currentStreak), prose: false)),
            CardEntry(id: "peak", titleKey: "stat_peak", metric: .tokens(summary.peakDayTokens)),
            CardEntry(id: "favorite_model", titleKey: "stat_favorite_model", metric: .line(trimmedModel.isEmpty ? "—" : summary.favoriteModel, prose: true)),
            CardEntry(id: "messages", titleKey: "stat_messages", metric: .line(Format.groupedTokens(summary.messages), prose: false)),
            CardEntry(id: "active_time", titleKey: "stat_active_time", metric: .line(TokenFormatting.duration(milliseconds: summary.activeTimeMs), prose: true)),
        ]
        return stride(from: 0, to: cards.count, by: 2).map { start in
            Array(cards[start..<min(start + 2, cards.count)])
        }
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        VStack(spacing: TokenSpacing.lg) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, pair in
                HStack(spacing: TokenSpacing.lg) {
                    ForEach(pair) { card in
                        GraphitePanel {
                            VStack(alignment: .leading, spacing: TokenSpacing.xs) {
                                Text(card.titleKey)
                                    .tokenFont(.bodySmall)
                                    .foregroundStyle(palette.onSurfaceVariant)
                                    .lineLimit(1)
                                switch card.metric {
                                case .tokens(let amount):
                                    FittedTokens(
                                        value: amount,
                                        style: .titleLarge,
                                        color: palette.metricNumber
                                    )
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                case .line(let text, let prose):
                                    FittedLine(
                                        text: text,
                                        style: prose ? .titleLarge.with(design: .default) : .titleLarge,
                                        color: palette.metricNumber
                                    )
                                }
                            }
                            .padding(TokenSpacing.xl)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#Preview("ValueBars & RangeCaption — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            ScrollView {
                VStack(spacing: TokenSpacing.lg) {
                    GraphitePanel {
                        VStack(spacing: TokenSpacing.md) {
                            ValueBars(bars: PreviewData.dailyBars)
                            RangeCaption(
                                start: PreviewData.dailyBars.first?.caption ?? "",
                                end: PreviewData.dailyBars.last?.caption ?? ""
                            )
                        }
                        .padding(TokenSpacing.xl)
                    }
                    GraphitePanel {
                        ValueBars(bars: PreviewData.weekdayBars, showAxis: true)
                            .padding(TokenSpacing.xl)
                    }
                }
                .padding(TokenSpacing.xl)
            }
        }
    }
}

#Preview("ValueBars & RangeCaption — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            ScrollView {
                VStack(spacing: TokenSpacing.lg) {
                    GraphitePanel {
                        VStack(spacing: TokenSpacing.md) {
                            ValueBars(bars: PreviewData.dailyBars)
                            RangeCaption(
                                start: PreviewData.dailyBars.first?.caption ?? "",
                                end: PreviewData.dailyBars.last?.caption ?? ""
                            )
                        }
                        .padding(TokenSpacing.xl)
                    }
                    GraphitePanel {
                        ValueBars(bars: PreviewData.weekdayBars, showAxis: true)
                            .padding(TokenSpacing.xl)
                    }
                }
                .padding(TokenSpacing.xl)
            }
        }
    }
}

#Preview("ShareFractionBar — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            GraphitePanel {
                VStack(spacing: TokenSpacing.lg) {
                    ShareFractionBar(tokens: 834_567, total: 1_234_567)
                    ShareFractionBar(tokens: 400_000, total: 1_234_567)
                    ShareFractionBar(tokens: 0, total: 1_234_567)
                }
                .padding(TokenSpacing.xl)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("ShareFractionBar — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            GraphitePanel {
                VStack(spacing: TokenSpacing.lg) {
                    ShareFractionBar(tokens: 834_567, total: 1_234_567)
                    ShareFractionBar(tokens: 400_000, total: 1_234_567)
                    ShareFractionBar(tokens: 0, total: 1_234_567)
                }
                .padding(TokenSpacing.xl)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("HistoryCards — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            ScrollView {
                HistoryCards(summary: PreviewData.historySummary)
                    .padding(TokenSpacing.xl)
            }
        }
    }
}

#Preview("HistoryCards — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            ScrollView {
                HistoryCards(summary: PreviewData.historySummary)
                    .padding(TokenSpacing.xl)
            }
        }
    }
}
