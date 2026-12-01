import SwiftUI
import TokenMonitorCore

/// Home overview screen ported from Android's `UsagePage`.
struct HomeScreen<Model: RemoteModeling>: View {
    let model: Model
    let onSettings: () -> Void
    let onLimits: () -> Void
    let onShare: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardDrag = HomeCardDrag()

    init(
        model: Model,
        onSettings: @escaping () -> Void,
        onLimits: @escaping () -> Void,
        onShare: (() -> Void)? = nil
    ) {
        self.model = model
        self.onSettings = onSettings
        self.onLimits = onLimits
        self.onShare = onShare
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let state = model.state
        let snapshot = state.snapshot

        ScrollView {
            LazyVStack(alignment: .leading, spacing: TokenSpacing.lg) {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(
                        title: String(localized: "nav_home"),
                        onSettings: { onSettings() },
                        onShare: onShare
                    ) {
                        DeviceStatus(snapshot: snapshot)
                    }
                    PeriodControl(selected: state.period) { period in
                        model.selectPeriod(period)
                    }
                }

                FailureText(failure: state.failure)

                if let snapshot {
                    let period = snapshot.period(state.period)
                    usageHeroCard(snapshot: snapshot, period: period, palette: palette)
                    limitsHeader(palette: palette)
                    limitsSection(snapshot: snapshot, layout: state.limitLayout, palette: palette)
                } else {
                    Button {
                        model.refresh()
                    } label: {
                        Text("retry")
                            .tokenFont(.bodyMedium)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, TokenSpacing.pageHorizontal)
            .padding(.top, TokenSpacing.pageTop)
            .padding(.bottom, TokenSpacing.pageBottom)
        }
        .scrollDisabled(cardDrag.draggingKey != nil)
        .refreshable { @MainActor in
            await performRemoteRefresh(self.model)
        }
    }

    private func usageHeroCard(
        snapshot: StatsSnapshot,
        period: PeriodSummary,
        palette: TokenPalette
    ) -> some View {
        GraphitePanel(blur: true) {
            VStack(alignment: .leading, spacing: 0) {
                Text("usage_total")
                    .tokenFont(.bodySmall)
                    .foregroundStyle(palette.onSurfaceVariant)

                FittedTokens(
                    value: period.totalTokens,
                    style: .displaySmall,
                    color: palette.metricNumber,
                    roll: true
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                RollingText(
                    text: TokenFormatting.localizedFormat("hero_cost", Format.costUsd(period.costUsd)),
                    style: .bodyMedium,
                    color: palette.onSurfaceVariant
                )

                if let updated = TokenFormatting.isoTimestamp(snapshot.updatedAt) {
                    Spacer().frame(height: TokenSpacing.md)
                    Text(verbatim: TokenFormatting.localizedFormat("updated", updated))
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.success)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }

    private func limitsHeader(palette: TokenPalette) -> some View {
        HStack(alignment: .center, spacing: TokenSpacing.md) {
            Text("quota_summary")
                .tokenFont(.titleMedium)
                .foregroundStyle(palette.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onLimits()
            } label: {
                Text("see_all")
                    .tokenFont(.bodyMedium.with(weight: .medium))
                    .foregroundStyle(palette.primary)
            }
            .buttonStyle(PressScaleButtonStyle())
        }
    }

    @ViewBuilder
    private func limitsSection(
        snapshot: StatsSnapshot,
        layout: LimitLayout,
        palette: TokenPalette
    ) -> some View {
        let entries = HomeLimitCardEntry.entries(from: snapshot, layout: layout)
        let homeKeys = entries.map(\.key)
        let byKey = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0) })
        let displayedKeys = cardDrag.displayed(homeKeys)
        let displayedEntries = displayedKeys.compactMap { byKey[$0] }

        if displayedEntries.isEmpty {
            let nothingChosen = !snapshot.providers.isEmpty
            Text(nothingChosen ? "limits_all_hidden" : "empty_limits")
                .tokenFont(.bodyMedium)
                .foregroundStyle(palette.onSurfaceVariant)
        } else {
            VStack(spacing: TokenSpacing.lg) {
                ForEach(displayedEntries) { entry in
                    HomeLimitCard(entry: entry)
                        .homeCardDrag(
                            drag: cardDrag,
                            key: entry.key,
                            keys: homeKeys
                        ) { reordered in
                            model.reorderHome(keys: reordered)
                        }
                        .accessibilityHomeReorderActions(
                            entry: entry,
                            keys: homeKeys
                        ) { reordered in
                            model.reorderHome(keys: reordered)
                        }
                }
            }
            .homeCardReorderContainer(drag: cardDrag)
            .animation(
                Motion.spring(reduceMotion: reduceMotion),
                value: displayedKeys
            )
        }
    }
}

#Preview("Home — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            HomeScreen(model: PreviewRemoteModel(), onSettings: {}, onLimits: {})
        }
    }
}

#Preview("Home — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            HomeScreen(model: PreviewRemoteModel(), onSettings: {}, onLimits: {})
        }
    }
}
