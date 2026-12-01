import SwiftUI
import TokenMonitorCore

private enum AnalysisPane: Equatable {
    case overview
    case trends
}

/// Analysis tab screen ported from Android's `AnalysisPage`.
struct AnalysisScreen<Model: RemoteModeling>: View {
    let model: Model
    let onSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pane: AnalysisPane = .overview
    @State private var shareByTool = true
    @State private var breakdownCross = false
    @State private var trendCost = false
    @State private var trendMonthly = false

    init(model: Model, onSettings: @escaping () -> Void) {
        self.model = model
        self.onSettings = onSettings
    }

    private var paneTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 8)),
            removal: .opacity.combined(with: .offset(y: -8))
        )
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let state = model.state
        let snapshot = state.snapshot

        ScrollView {
            LazyVStack(alignment: .leading, spacing: TokenSpacing.lg) {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(
                        title: String(localized: "nav_analysis"),
                        onSettings: { onSettings() }
                    ) {
                        DeviceStatus(snapshot: snapshot)
                    }
                    ChoiceRow(
                        options: [
                            (AnalysisPane.overview, LocalizedStringKey("dash_overview")),
                            (AnalysisPane.trends, LocalizedStringKey("dash_trends")),
                        ],
                        selected: pane
                    ) { next in
                        withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
                            pane = next
                        }
                    }
                }

                FailureText(failure: state.failure)

                if let snapshot, snapshot.history != nil || !snapshot.daily.isEmpty {
                    Group {
                        if pane == .overview {
                            overviewSection(
                                snapshot: snapshot,
                                periodId: state.period,
                                palette: palette
                            )
                        } else {
                            trendsSection(snapshot: snapshot)
                        }
                    }
                    .id(pane)
                    .transition(paneTransition)
                } else {
                    Text("empty_history")
                        .tokenFont(.bodyMedium)
                        .foregroundStyle(palette.onSurfaceVariant)
                }
            }
            .padding(.horizontal, TokenSpacing.pageHorizontal)
            .padding(.top, TokenSpacing.pageTop)
            .padding(.bottom, TokenSpacing.pageBottom)
        }
        .refreshable { @MainActor in
            await performRemoteRefresh(self.model)
        }
    }

    @ViewBuilder
    private func overviewSection(
        snapshot: StatsSnapshot,
        periodId: PeriodId,
        palette: TokenPalette
    ) -> some View {
        let period = snapshot.period(periodId)
        let weekdays = AnalysisFormatting.weekdayBuckets(snapshot.daily)
        let devices = snapshot.devices.sorted { lhs, rhs in
            let leftTokens = lhs.tokens(periodId)
            let rightTokens = rhs.tokens(periodId)
            if leftTokens != rightTokens { return leftTokens > rightTokens }
            return lhs.hostname < rhs.hostname
        }

        VStack(alignment: .leading, spacing: TokenSpacing.lg) {
            if let summary = snapshot.history {
                HistoryCards(summary: summary)
            }

            if snapshot.daily.contains(where: { $0.tokens != nil }) {
                Text("dash_trends")
                    .tokenFont(.titleMedium)
                    .foregroundStyle(palette.onSurface)

                GraphitePanel {
                    VStack(spacing: TokenSpacing.md) {
                        ValueBars(
                            bars: snapshot.daily.map { day in
                                ChartBar(
                                    value: day.tokens.map(Double.init),
                                    caption: AnalysisFormatting.dayLabel(day.date)
                                )
                            }
                        )
                        if let first = snapshot.daily.first, let last = snapshot.daily.last {
                            RangeCaption(
                                start: AnalysisFormatting.dayLabel(first.date),
                                end: AnalysisFormatting.dayLabel(last.date)
                            )
                        }
                    }
                    .padding(TokenSpacing.xl)
                }
            }

            if weekdays.contains(where: { $0.tokens > 0 }) {
                Text("by_weekday")
                    .tokenFont(.titleMedium)
                    .foregroundStyle(palette.onSurface)

                GraphitePanel {
                    VStack(spacing: TokenSpacing.md) {
                        ValueBars(
                            bars: weekdays.map { bucket in
                                ChartBar(value: Double(bucket.tokens), caption: bucket.label)
                            },
                            showAxis: true
                        )
                    }
                    .padding(TokenSpacing.xl)
                }
            }

            Text("share_title")
                .tokenFont(.titleMedium)
                .foregroundStyle(palette.onSurface)

            ChoiceRow(
                options: [
                    (true, "by_tool"),
                    (false, "by_model"),
                ],
                selected: shareByTool
            ) { next in
                withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
                    shareByTool = next
                }
            }

            PeriodControl(selected: periodId) { next in
                model.selectPeriod(next)
            }

            shareBody(period: period, palette: palette)

            ChoiceRow(
                options: [
                    (false, "breakdown_lists"),
                    (true, "analysis_cross"),
                ],
                selected: breakdownCross
            ) { next in
                withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
                    breakdownCross = next
                }
            }

            breakdownBody(period: period, palette: palette)

            Text("devices_tile")
                .tokenFont(.titleMedium)
                .foregroundStyle(palette.onSurface)

            if devices.isEmpty {
                Text("empty_devices")
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(palette.onSurfaceVariant)
            } else {
                ForEach(devices, id: \.deviceId) { device in
                    DeviceRow(device: device, period: periodId)
                }
            }
        }
    }

    private func shareBody(period: PeriodSummary, palette: TokenPalette) -> some View {
        let rows = Array(
            (shareByTool ? period.clients : period.models)
                .filter { $0.tokens > 0 }
                .prefix(5)
        )
        return VStack(alignment: .leading, spacing: TokenSpacing.lg) {
            if rows.isEmpty {
                Text("empty_history")
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(palette.onSurfaceVariant)
            } else {
                ForEach(rows, id: \.id) { row in
                    UsageAmountRow(
                        name: TokenFormatting.usageLabel(id: row.id, isModel: !shareByTool),
                        tokens: row.tokens,
                        total: period.totalTokens
                    )
                }
            }
        }
        .id(shareByTool)
        .transition(.opacity)
    }

    private func breakdownBody(period: PeriodSummary, palette: TokenPalette) -> some View {
        VStack(alignment: .leading, spacing: TokenSpacing.lg) {
            if !breakdownCross {
                RankedBlock(
                    title: "by_tool",
                    rows: period.clients,
                    total: period.totalTokens,
                    isModel: false
                )
                RankedBlock(
                    title: "by_model",
                    rows: period.models,
                    total: period.totalTokens,
                    isModel: true
                )
            } else if period.toolModels.isEmpty {
                Text("empty_models")
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(palette.onSurfaceVariant)
            } else {
                ForEach(period.toolModels, id: \.toolId) { group in
                    let toolTotal = group.models.reduce(0) { $0 + $1.tokens }
                    Text(verbatim: TokenFormatting.providerName(group.toolId))
                        .tokenFont(.titleMedium)
                        .foregroundStyle(palette.onSurface)
                    ForEach(group.models, id: \.id) { modelRow in
                        UsageAmountRow(
                            name: TokenFormatting.usageLabel(id: modelRow.id, isModel: true),
                            tokens: modelRow.tokens,
                            total: toolTotal
                        )
                    }
                }
            }
        }
        .id(breakdownCross)
        .transition(.opacity)
    }

    private func trendsSection(snapshot: StatsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: TokenSpacing.lg) {
            ChoiceRow(
                options: [
                    (false, "metric_tokens"),
                    (true, "metric_cost"),
                ],
                selected: trendCost
            ) { next in
                trendCost = next
            }

            ChoiceRow(
                options: [
                    (false, "group_day"),
                    (true, "group_month"),
                ],
                selected: trendMonthly
            ) { next in
                trendMonthly = next
            }

            GraphitePanel {
                VStack(spacing: TokenSpacing.md) {
                    if trendMonthly {
                        ValueBars(
                            bars: snapshot.monthly.map { month in
                                ChartBar(
                                    value: trendCost ? month.costUsd : Double(month.tokens),
                                    caption: month.month
                                )
                            },
                            money: trendCost
                        )
                        if let first = snapshot.monthly.first, let last = snapshot.monthly.last {
                            RangeCaption(start: first.month, end: last.month)
                        }
                    } else {
                        ValueBars(
                            bars: snapshot.daily.map { day in
                                ChartBar(
                                    value: trendCost ? day.costUsd : day.tokens.map(Double.init),
                                    caption: AnalysisFormatting.dayLabel(day.date)
                                )
                            },
                            money: trendCost
                        )
                        if let first = snapshot.daily.first, let last = snapshot.daily.last {
                            RangeCaption(
                                start: AnalysisFormatting.dayLabel(first.date),
                                end: AnalysisFormatting.dayLabel(last.date)
                            )
                        }
                    }
                }
                .padding(TokenSpacing.xl)
            }
        }
    }
}

#Preview("Analysis — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            AnalysisScreen(model: PreviewRemoteModel(), onSettings: {})
        }
    }
}

#Preview("Analysis — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            AnalysisScreen(model: PreviewRemoteModel(), onSettings: {})
        }
    }
}
