import SwiftUI
import TokenMonitorCore

/// Appearance mode picker (Follow system / Light / Dark), stored via `@AppStorage` and
/// ported from Android's `ThemePanel` in `DisplaySettings.kt`.
struct ThemePanel: View {
    let onChanged: () -> Void

    @AppStorage(DisplaySettingsStorage.appThemeKey) private var selected: AppTheme = .system
    @Environment(\.colorScheme) private var colorScheme

    init(onChanged: @escaping () -> Void) {
        self.onChanged = onChanged
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)

        GraphitePanel {
            VStack(alignment: .leading, spacing: TokenSpacing.xs) {
                Text("theme_title")
                    .tokenFont(.titleMedium)
                    .foregroundStyle(palette.onSurface)

                ForEach(AppTheme.allCases) { choice in
                    let active = choice == selected
                    Button {
                        guard selected != choice else { return }
                        selected = choice
                        onChanged()
                    } label: {
                        HStack(alignment: .center, spacing: TokenSpacing.md) {
                            Text(choice.titleKey)
                                .tokenFont(.bodyMedium.with(weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? palette.primary : palette.onSurface)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if active {
                                Text(verbatim: "✓")
                                    .tokenFont(.bodyMedium.with(weight: .semibold))
                                    .foregroundStyle(palette.primary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? [.isSelected] : [])
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

/// Controls what Home shows of each limit provider: visibility, order, and chosen windows.
/// Ported from Android's `LimitProvidersPanel` in `DisplaySettings.kt`.
struct LimitProvidersPanel: View {
    let providers: [LimitProvider]
    let layout: LimitLayout
    let onVisible: (String, Bool) -> Void
    let onMove: (String, Int) -> Void
    let onResetOrder: () -> Void
    let onWindow: (LimitProvider, LimitWindow, Bool) -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(
        providers: [LimitProvider],
        layout: LimitLayout,
        onVisible: @escaping (String, Bool) -> Void,
        onMove: @escaping (String, Int) -> Void,
        onResetOrder: @escaping () -> Void,
        onWindow: @escaping (LimitProvider, LimitWindow, Bool) -> Void
    ) {
        self.providers = providers
        self.layout = layout
        self.onVisible = onVisible
        self.onMove = onMove
        self.onResetOrder = onResetOrder
        self.onWindow = onWindow
    }

    private struct IndexedProvider: Identifiable {
        let id: String
        let index: Int
        let key: String
        let provider: LimitProvider
    }

    private var indexedProviders: [IndexedProvider] {
        var counts: [String: Int] = [:]
        return providers.enumerated().map { index, provider in
            let key = provider.layoutKey()
            let seen = counts[key, default: 0]
            counts[key] = seen + 1
            return IndexedProvider(
                id: seen == 0 ? key : "\(key)#\(seen)",
                index: index,
                key: key,
                provider: provider
            )
        }
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let rows = indexedProviders

        GraphitePanel {
            VStack(alignment: .leading, spacing: TokenSpacing.xs) {
                Text("limit_providers_title")
                    .tokenFont(.titleMedium)
                    .foregroundStyle(palette.onSurface)

                Text("limit_providers_note")
                    .tokenFont(.bodySmall)
                    .foregroundStyle(palette.onSurfaceVariant)

                if rows.isEmpty {
                    Text("limit_providers_empty")
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .padding(.top, TokenSpacing.md)
                }

                ForEach(rows) { row in
                    providerSection(row: row, totalCount: rows.count, palette: palette)
                }

                if layout.customOrder && !rows.isEmpty {
                    QuietAction(label: String(localized: "limit_providers_reset")) {
                        onResetOrder()
                    }
                }
            }
            .padding(TokenSpacing.xl)
        }
    }

    @ViewBuilder
    private func providerSection(
        row: IndexedProvider,
        totalCount: Int,
        palette: TokenPalette
    ) -> some View {
        let provider = row.provider
        let key = row.key
        let name = DisplayFormatting.providerLabel(provider)
        let hidden = layout.isHidden(provider)

        HStack(alignment: .center, spacing: 0) {
            Text(verbatim: name)
                .tokenFont(.bodyMedium)
                .foregroundStyle(hidden ? palette.onSurfaceVariant : palette.onSurface)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            MoveOrderButton(
                glyph: "↑",
                description: TokenFormatting.localizedFormat("move_up", name),
                enabled: row.index > 0
            ) {
                onMove(key, -1)
            }

            MoveOrderButton(
                glyph: "↓",
                description: TokenFormatting.localizedFormat("move_down", name),
                enabled: row.index < totalCount - 1
            ) {
                onMove(key, 1)
            }

            Spacer().frame(width: TokenSpacing.md)

            GlassSwitch(checked: !hidden) { visible in
                onVisible(key, visible)
            }
            .accessibilityLabel(
                Text(verbatim: TokenFormatting.localizedFormat("show_provider", name))
            )
        }
        .frame(maxWidth: .infinity, minHeight: 52)

        if !hidden && !provider.windows.isEmpty {
            let chosen = layout.homeWindows(provider)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(provider.windows.enumerated()), id: \.offset) { _, window in
                    WindowChoiceRow(
                        label: TokenFormatting.windowLabel(window),
                        checked: chosen.contains(window)
                    ) { checked in
                        onWindow(provider, window, checked)
                    }
                }
            }
            .padding(.leading, TokenSpacing.lg)
            .padding(.bottom, TokenSpacing.sm)
        }
    }
}

private struct MoveOrderButton: View {
    let glyph: String
    let description: String
    let enabled: Bool
    let onClick: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        Button {
            onClick()
        } label: {
            Text(verbatim: glyph)
                .tokenFont(.bodyMedium.with(weight: .semibold))
                .foregroundStyle(palette.primary.opacity(enabled ? 1.0 : 0.25))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(verbatim: description))
    }
}

private struct WindowChoiceRow: View {
    let label: String
    let checked: Bool
    let onChange: (Bool) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        Button {
            onChange(!checked)
        } label: {
            HStack(alignment: .center, spacing: 0) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(checked ? palette.primary : palette.onSurfaceVariant)
                    .frame(width: 28, alignment: .leading)
                    .accessibilityHidden(true)

                Text(verbatim: label)
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(checked ? palette.onSurface : palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, TokenSpacing.md)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(
                label,
                isOn: Binding(get: { checked }, set: { onChange($0) })
            )
        }
    }
}

/// Standalone display settings screen combining appearance and Home limits configuration.
struct DisplaySettingsScreen<Model: RemoteModeling>: View {
    let model: Model
    let onBack: (() -> Void)?

    init(model: Model, onBack: (() -> Void)? = nil) {
        self.model = model
        self.onBack = onBack
    }

    var body: some View {
        let state = model.state
        let providers = (state.snapshot?.providers ?? []).inLayoutOrder(state.limitLayout)

        ScrollView {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                PageHeader(
                    title: String(localized: "theme_title"),
                    onBack: onBack.map { back in { back() } }
                )

                ThemePanel {
                    model.displayChanged()
                }

                LimitProvidersPanel(
                    providers: providers,
                    layout: state.limitLayout,
                    onVisible: { key, visible in model.setProviderVisible(key: key, visible: visible) },
                    onMove: { key, delta in model.moveProvider(key: key, delta: delta) },
                    onResetOrder: { model.resetProviderOrder() },
                    onWindow: { provider, window, visible in
                        model.setHomeWindow(provider: provider, window: window, visible: visible)
                    }
                )
            }
            .padding(.horizontal, TokenSpacing.pageHorizontal)
            .padding(.top, TokenSpacing.pageTop)
            .padding(.bottom, TokenSpacing.pageBottom)
        }
    }
}

#Preview("DisplaySettings — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            DisplaySettingsScreen(model: PreviewRemoteModel())
        }
    }
}

#Preview("DisplaySettings — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            DisplaySettingsScreen(model: PreviewRemoteModel())
        }
    }
}
