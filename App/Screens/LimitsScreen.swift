import SwiftUI
import TokenMonitorCore

/// Full list of limit providers and all of their windows, ported from Android's `LimitsPage`.
struct LimitsScreen<Model: RemoteModeling>: View {
    let model: Model
    let onSettings: () -> Void
    let onBack: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(
        model: Model,
        onSettings: @escaping () -> Void,
        onBack: @escaping () -> Void
    ) {
        self.model = model
        self.onSettings = onSettings
        self.onBack = onBack
    }

    private struct ProviderRowItem: Identifiable {
        let id: String
        let provider: LimitProvider
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let state = model.state
        let ordered = (state.snapshot?.providers ?? []).inLayoutOrder(state.limitLayout)
        let items = ordered.enumerated().map { index, provider in
            ProviderRowItem(
                id: "\(index):\(provider.provider):\(provider.accountKey)",
                provider: provider
            )
        }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: TokenSpacing.lg) {
                PageHeader(
                    title: String(localized: "limits"),
                    onSettings: { onSettings() },
                    onBack: { onBack() }
                ) {
                    Text("quota_summary")
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                }

                FailureText(failure: state.failure)

                if items.isEmpty {
                    Text("empty_limits")
                        .tokenFont(.bodyMedium)
                        .foregroundStyle(palette.onSurfaceVariant)
                } else {
                    ForEach(items) { item in
                        providerCard(item.provider, palette: palette)
                    }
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

    private func providerCard(_ provider: LimitProvider, palette: TokenPalette) -> some View {
        GraphitePanel {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: TokenSpacing.md) {
                    Text(verbatim: TokenFormatting.providerName(provider.provider))
                        .tokenFont(.titleMedium)
                        .foregroundStyle(palette.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    let plan = provider.planLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !plan.isEmpty {
                        Text(verbatim: plan)
                            .tokenFont(.bodySmall)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                }

                let status = ScreenMessages.providerStatusText(provider.status)
                if provider.stale || status != nil {
                    let bits = [
                        provider.stale ? String(localized: "stale") : nil,
                        status,
                    ].compactMap { $0 }
                    Text(verbatim: bits.joined(separator: " · "))
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.error)
                }

                ForEach(Array(provider.windows.enumerated()), id: \.offset) { _, window in
                    WindowRow(window: window)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("Limits — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            LimitsScreen(model: PreviewRemoteModel(), onSettings: {}, onBack: {})
        }
    }
}

#Preview("Limits — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            LimitsScreen(model: PreviewRemoteModel(), onSettings: {}, onBack: {})
        }
    }
}
