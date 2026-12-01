import SwiftUI
import TokenMonitorCore

/// Shared usage-attribution list screen ported from Android's `AttributionPage`,
/// backing both `ToolsScreen` and `ModelsScreen`.
struct AttributionScreen: View {
    let title: String
    let snapshot: StatsSnapshot?
    let failure: HubFailure?
    let period: PeriodId
    let rows: [ClientUsage]
    let emptyText: String
    let nameOf: (ClientUsage) -> String
    let onSettings: () -> Void
    let onPeriod: (PeriodId) -> Void
    let onRefresh: @MainActor @Sendable () async -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        snapshot: StatsSnapshot?,
        failure: HubFailure?,
        period: PeriodId,
        rows: [ClientUsage],
        emptyText: String,
        nameOf: @escaping (ClientUsage) -> String,
        onSettings: @escaping () -> Void,
        onPeriod: @escaping (PeriodId) -> Void,
        onRefresh: @escaping @MainActor @Sendable () async -> Void
    ) {
        self.title = title
        self.snapshot = snapshot
        self.failure = failure
        self.period = period
        self.rows = rows
        self.emptyText = emptyText
        self.nameOf = nameOf
        self.onSettings = onSettings
        self.onPeriod = onPeriod
        self.onRefresh = onRefresh
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let total = snapshot?.period(period).totalTokens ?? 0

        ScrollView {
            LazyVStack(alignment: .leading, spacing: TokenSpacing.lg) {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(
                        title: title,
                        onSettings: { onSettings() }
                    ) {
                        DeviceStatus(snapshot: snapshot)
                    }
                    PeriodControl(selected: period) { next in
                        onPeriod(next)
                    }
                }

                FailureText(failure: failure)

                if rows.isEmpty {
                    Text(verbatim: emptyText)
                        .tokenFont(.bodyMedium)
                        .foregroundStyle(palette.onSurfaceVariant)
                } else {
                    ForEach(rows, id: \.id) { row in
                        UsageAmountRow(
                            name: nameOf(row),
                            tokens: row.tokens,
                            total: total
                        )
                    }
                }
            }
            .padding(.horizontal, TokenSpacing.pageHorizontal)
            .padding(.top, TokenSpacing.pageTop)
            .padding(.bottom, TokenSpacing.pageBottom)
        }
        .refreshable { @MainActor in
            let refresh = self.onRefresh
            await refresh()
        }
    }
}

private struct AttributionScreenPreview: View {
    @State private var model = PreviewRemoteModel()

    var body: some View {
        let state = model.state
        let rows = (state.snapshot?.period(state.period).clients ?? []).filter { $0.tokens > 0 }
        AppBackdrop {
            AttributionScreen(
                title: String(localized: "nav_tools"),
                snapshot: state.snapshot,
                failure: state.failure,
                period: state.period,
                rows: rows,
                emptyText: String(localized: "empty_clients"),
                nameOf: { TokenFormatting.providerName($0.id) },
                onSettings: {},
                onPeriod: { model.selectPeriod($0) },
                onRefresh: { @MainActor in
                    await performRemoteRefresh(self.model)
                }
            )
        }
    }
}

#Preview("Attribution — Light") {
    TokenMonitorTheme(theme: .light) {
        AttributionScreenPreview()
    }
}

#Preview("Attribution — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AttributionScreenPreview()
    }
}
