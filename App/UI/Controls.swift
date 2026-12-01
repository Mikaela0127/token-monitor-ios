import SwiftUI
import TokenMonitorCore

/// Frosted single-line text or password input field ported from Android's `GlassField`.
struct GlassField: View {
    let value: String
    let onValueChange: (String) -> Void
    let label: String
    let secret: Bool
    let placeholder: String?

    @Environment(\.colorScheme) private var colorScheme

    init(
        value: String,
        onValueChange: @escaping (String) -> Void,
        label: String,
        secret: Bool = false,
        placeholder: String? = nil
    ) {
        self.value = value
        self.onValueChange = onValueChange
        self.label = label
        self.secret = secret
        self.placeholder = placeholder
    }

    private var binding: Binding<String> {
        Binding(get: { value }, set: { onValueChange($0) })
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        VStack(alignment: .leading, spacing: TokenSpacing.sm) {
            Text(verbatim: label)
                .tokenFont(.bodySmall)
                .foregroundStyle(palette.onSurfaceVariant)
            SoftGlass(cornerRadius: TokenRadius.large, veil: 1.0, blur: true) {
                ZStack(alignment: .leading) {
                    if value.isEmpty, let placeholder {
                        Text(verbatim: placeholder)
                            .tokenFont(.bodyMedium)
                            .foregroundStyle(palette.onSurfaceVariant)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .allowsHitTesting(false)
                    }
                    Group {
                        if secret {
                            SecureField("", text: binding)
                        } else {
                            TextField("", text: binding)
                        }
                    }
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(palette.onSurface)
                    .tint(palette.primary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(Text(verbatim: label))
                }
                .padding(.horizontal, TokenSpacing.xl)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            }
        }
    }
}

/// Primary pill action button ported from Android's `CapsuleButton`.
struct CapsuleButton: View {
    let label: String
    let enabled: Bool
    let onClick: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(label: String, enabled: Bool = true, onClick: @escaping () -> Void) {
        self.label = label
        self.enabled = enabled
        self.onClick = onClick
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        Button(action: onClick) {
            Text(verbatim: label)
                .tokenFont(.titleMedium)
                .foregroundStyle(palette.onPrimary)
                .padding(.horizontal, TokenSpacing.xl)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(palette.primary.opacity(enabled ? 1.0 : 0.38), in: Capsule())
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!enabled)
    }
}

/// Low-emphasis inline text button ported from Android's `QuietAction`.
struct QuietAction: View {
    let label: String
    let enabled: Bool
    let emphasis: Bool
    let onClick: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(
        label: String,
        enabled: Bool = true,
        emphasis: Bool = false,
        onClick: @escaping () -> Void
    ) {
        self.label = label
        self.enabled = enabled
        self.emphasis = emphasis
        self.onClick = onClick
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        Button(action: onClick) {
            Text(verbatim: label)
                .tokenFont(.bodyMedium.with(weight: emphasis ? .semibold : .regular))
                .foregroundStyle(palette.primary.opacity(enabled ? 1.0 : 0.38))
                .padding(.horizontal, TokenSpacing.lg)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!enabled)
    }
}

/// Custom-styled toggle switch ported from Android's `GlassSwitch`.
struct GlassSwitch: View {
    let checked: Bool
    let onCheckedChange: (Bool) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(checked: Bool, onCheckedChange: @escaping (Bool) -> Void) {
        self.checked = checked
        self.onCheckedChange = onCheckedChange
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let trackColor = checked ? palette.switchTrackOn : palette.switchTrackOff
        let thumbColor = checked ? palette.switchThumbOn : palette.switchThumbOff

        Button {
            onCheckedChange(!checked)
        } label: {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .animation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion), value: checked)
                Circle()
                    .fill(thumbColor)
                    .frame(width: 27, height: 27)
                    .padding(2)
                    .offset(x: checked ? 20 : 0)
                    .animation(Motion.spring(reduceMotion: reduceMotion), value: checked)
                    .animation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion), value: checked)
            }
            .frame(width: 51, height: 31)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(
                "",
                isOn: Binding(get: { checked }, set: { onCheckedChange($0) })
            )
            .labelsHidden()
        }
    }
}

/// 44pt circular glass icon button ported from Android's `GlassIconButton`.
struct GlassIconButton: View {
    let systemImage: String
    let description: String
    let onClick: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(systemImage: String, description: String, onClick: @escaping () -> Void) {
        self.systemImage = systemImage
        self.description = description
        self.onClick = onClick
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        Button(action: onClick) {
            SoftGlass(shape: Circle(), veil: 1.0, blur: false) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(palette.onSurface)
                    .frame(width: 22, height: 22)
                    .frame(width: 44, height: 44)
            }
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel(Text(verbatim: description))
    }
}

/// Top page header with title, subtitle slot, and optional back, share, and settings actions,
/// ported from Android's `PageHeader`.
struct PageHeader<Subtitle: View>: View {
    let title: String
    let onSettings: (() -> Void)?
    let onBack: (() -> Void)?
    let onShare: (() -> Void)?
    let subtitle: () -> Subtitle

    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        onSettings: (() -> Void)? = nil,
        onBack: (() -> Void)? = nil,
        onShare: (() -> Void)? = nil,
        @ViewBuilder subtitle: @escaping () -> Subtitle
    ) {
        self.title = title
        self.onSettings = onSettings
        self.onBack = onBack
        self.onShare = onShare
        self.subtitle = subtitle
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        HStack(alignment: .center, spacing: 0) {
            if let onBack {
                GlassIconButton(
                    systemImage: TokenIcon.back,
                    description: String(localized: "back"),
                    onClick: onBack
                )
                Spacer().frame(width: TokenSpacing.lg)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .tokenFont(.headlineSmall)
                    .foregroundStyle(palette.onSurface)
                subtitle()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onShare {
                Spacer().frame(width: TokenSpacing.md)
                GlassIconButton(
                    systemImage: TokenIcon.share,
                    description: String(localized: "poster_share"),
                    onClick: onShare
                )
            }

            if let onSettings {
                Spacer().frame(width: TokenSpacing.md)
                GlassIconButton(
                    systemImage: TokenIcon.settings,
                    description: String(localized: "settings"),
                    onClick: onSettings
                )
            }
        }
        .padding(.bottom, TokenSpacing.xxl)
    }
}

extension PageHeader where Subtitle == EmptyView {
    init(
        title: String,
        onSettings: (() -> Void)? = nil,
        onBack: (() -> Void)? = nil,
        onShare: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            onSettings: onSettings,
            onBack: onBack,
            onShare: onShare,
            subtitle: { EmptyView() }
        )
    }
}

/// Option descriptor for `ChoiceRow`.
struct ChoiceOption<Value: Equatable>: Identifiable {
    let id: Int
    let value: Value
    let labelKey: LocalizedStringKey

    init(id: Int, value: Value, labelKey: LocalizedStringKey) {
        self.id = id
        self.value = value
        self.labelKey = labelKey
    }
}

/// Reusable frosted segmented selector backed by `SelectionCapsule`,
/// ported from Android's `ChoiceRow`.
struct ChoiceRow<Value: Equatable>: View {
    let options: [ChoiceOption<Value>]
    let selected: Value
    let onSelect: (Value) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var controlHeight: CGFloat = 48

    init(
        options: [(Value, LocalizedStringKey)],
        selected: Value,
        onSelect: @escaping (Value) -> Void
    ) {
        self.options = options.enumerated().map { index, pair in
            ChoiceOption(id: index, value: pair.0, labelKey: pair.1)
        }
        self.selected = selected
        self.onSelect = onSelect
    }

    private var selectedIndex: Int {
        options.firstIndex(where: { $0.value == selected }) ?? 0
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        SoftGlass(shape: Capsule(), veil: 1.0, blur: true) {
            SelectionCapsule(
                selected: selectedIndex,
                count: options.count,
                color: palette.selectionThumb
            ) {
                HStack(spacing: 0) {
                    ForEach(options) { option in
                        let isSelected = option.value == selected
                        Button {
                            onSelect(option.value)
                        } label: {
                            Text(option.labelKey)
                                .tokenFont(.bodyMedium.with(weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? palette.onSurface : palette.onSurfaceVariant)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, TokenSpacing.sm)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                                .animation(Motion.tween(Motion.fadeDuration, reduceMotion: reduceMotion), value: isSelected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
            .padding(TokenSpacing.xs)
        }
        .frame(maxWidth: .infinity)
        .frame(height: min(max(controlHeight, 48), 64))
    }
}

/// Today / Month / All time segmented control ported from Android's `PeriodControl`.
struct PeriodControl: View {
    let selected: PeriodId
    let onSelect: (PeriodId) -> Void

    init(selected: PeriodId, onSelect: @escaping (PeriodId) -> Void) {
        self.selected = selected
        self.onSelect = onSelect
    }

    var body: some View {
        ChoiceRow(
            options: [
                (.today, "today"),
                (.month, "month"),
                (.allTime, "all_time"),
            ],
            selected: selected,
            onSelect: onSelect
        )
    }
}

private struct GlassFieldPreview: View {
    @State private var url = "https://hub.example.com"
    @State private var secret = ""

    var body: some View {
        AppBackdrop {
            VStack(spacing: TokenSpacing.lg) {
                GlassField(
                    value: url,
                    onValueChange: { url = $0 },
                    label: String(localized: "hub_url"),
                    placeholder: "https://..."
                )
                GlassField(
                    value: secret,
                    onValueChange: { secret = $0 },
                    label: String(localized: "hub_secret"),
                    secret: true,
                    placeholder: String(localized: "secret_keep")
                )
            }
            .padding(TokenSpacing.xl)
        }
    }
}

private struct ButtonsPreview: View {
    var body: some View {
        AppBackdrop {
            VStack(spacing: TokenSpacing.lg) {
                CapsuleButton(label: String(localized: "connect"), enabled: true) {}
                CapsuleButton(label: String(localized: "save"), enabled: false) {}
                HStack(spacing: TokenSpacing.md) {
                    QuietAction(label: String(localized: "cancel")) {}
                    QuietAction(label: String(localized: "pair_action"), emphasis: true) {}
                    QuietAction(label: String(localized: "forget_link"), enabled: false) {}
                }
                HStack(spacing: TokenSpacing.lg) {
                    GlassIconButton(systemImage: TokenIcon.back, description: String(localized: "back")) {}
                    GlassIconButton(systemImage: TokenIcon.share, description: String(localized: "poster_share")) {}
                    GlassIconButton(systemImage: TokenIcon.settings, description: String(localized: "settings")) {}
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

private struct SwitchAndHeaderPreview: View {
    @State private var checked = true
    @State private var period: PeriodId = .today

    var body: some View {
        AppBackdrop {
            VStack(alignment: .leading, spacing: TokenSpacing.xl) {
                PageHeader(
                    title: String(localized: "nav_home"),
                    onSettings: {},
                    onBack: {},
                    onShare: {}
                ) {
                    DeviceStatus(snapshot: PreviewData.snapshot)
                }
                PeriodControl(selected: period) { period = $0 }
                HStack {
                    Text("settings").tokenFont(.titleMedium)
                    Spacer()
                    GlassSwitch(checked: checked) { checked = $0 }
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("GlassField — Light") {
    TokenMonitorTheme(theme: .light) {
        GlassFieldPreview()
    }
}

#Preview("GlassField — Dark") {
    TokenMonitorTheme(theme: .dark) {
        GlassFieldPreview()
    }
}

#Preview("Buttons & GlassIconButton — Light") {
    TokenMonitorTheme(theme: .light) {
        ButtonsPreview()
    }
}

#Preview("Buttons & GlassIconButton — Dark") {
    TokenMonitorTheme(theme: .dark) {
        ButtonsPreview()
    }
}

#Preview("PageHeader, PeriodControl & GlassSwitch — Light") {
    TokenMonitorTheme(theme: .light) {
        SwitchAndHeaderPreview()
    }
}

#Preview("PageHeader, PeriodControl & GlassSwitch — Dark") {
    TokenMonitorTheme(theme: .dark) {
        SwitchAndHeaderPreview()
    }
}
