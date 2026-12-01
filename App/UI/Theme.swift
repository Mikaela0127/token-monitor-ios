import Foundation
import SwiftUI
import TokenMonitorCore

/// User-selectable appearance mode, matching Android's `AppTheme`.
enum AppTheme: String, CaseIterable, Sendable, Hashable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var titleKey: LocalizedStringKey {
        switch self {
        case .system: return "theme_system"
        case .light: return "theme_light"
        case .dark: return "theme_dark"
        }
    }
}

/// Semantic colour tokens ported from Android's `Theme.kt`, `SoftGlass.kt`, and `RemoteApp.kt`.
struct TokenPalette: Sendable, Equatable {
    let primary: Color
    let onPrimary: Color
    let background: Color
    let onBackground: Color
    let surface: Color
    let onSurface: Color
    let surfaceVariant: Color
    let onSurfaceVariant: Color
    let outline: Color
    let outlineVariant: Color
    let error: Color
    let onError: Color

    let chartPrimary: Color
    let success: Color
    let warning: Color
    let progressTrack: Color
    let metricNumber: Color

    let selectionThumb: Color
    let backdropTop: Color
    let backdropMid: Color
    let backdropBottom: Color
    let backdropGlowTop: Color
    let backdropGlowBottom: Color

    let switchTrackOn: Color
    let switchTrackOff: Color
    let switchThumbOn: Color
    let switchThumbOff: Color

    let navSelected: Color
    let navIdle: Color
    let navHighlight: Color
    let navBorder: Color

    static let dark = TokenPalette(
        primary: Color(hex: 0xF2F2F7),
        onPrimary: Color(hex: 0x111111),
        background: Color(hex: 0x000000),
        onBackground: Color(hex: 0xF5F5F7),
        surface: Color(hex: 0x1C1C1E),
        onSurface: Color(hex: 0xF5F5F7),
        surfaceVariant: Color(hex: 0x2C2C2E),
        onSurfaceVariant: Color(hex: 0xC7C7CC),
        outline: Color(hex: 0x48484A),
        outlineVariant: Color(hex: 0x3A3A3C),
        error: Color(hex: 0xFF8A96),
        onError: Color(hex: 0x1C1C1E),
        chartPrimary: Color(hex: 0x8EB4E0),
        success: Color(hex: 0xD1D1D6),
        warning: Color(hex: 0xF0A36A),
        progressTrack: Color(hex: 0x3A3A3C),
        metricNumber: Color(hex: 0xF5F5F7),
        selectionThumb: Color.white.opacity(0.28),
        backdropTop: Color(hex: 0x000000),
        backdropMid: Color(hex: 0x0C0C0E),
        backdropBottom: Color(hex: 0x000000),
        backdropGlowTop: Color(hex: 0x73BDF5, opacity: 0.22),
        backdropGlowBottom: Color(hex: 0xB7EAD4, opacity: 0.14),
        switchTrackOn: Color(hex: 0xE5E5EA),
        switchTrackOff: Color(hex: 0x3A3A3C),
        switchThumbOn: Color(hex: 0x1C1C1E),
        switchThumbOff: .white,
        navSelected: Color(hex: 0xF5F5F7),
        navIdle: Color(hex: 0xAEAEB2),
        navHighlight: Color.white.opacity(0.22),
        navBorder: Color.white.opacity(0.25)
    )

    static let light = TokenPalette(
        primary: Color(hex: 0x2563EB),
        onPrimary: .white,
        background: Color(hex: 0xF6F7F9),
        onBackground: Color(hex: 0x1C1F26),
        surface: .white,
        onSurface: Color(hex: 0x1C1F26),
        surfaceVariant: Color(hex: 0xEDEFF3),
        onSurfaceVariant: Color(hex: 0x5B626D),
        outline: Color(hex: 0xB6BEC8),
        outlineVariant: Color(hex: 0xD9DEE5),
        error: Color(hex: 0xC53B53),
        onError: .white,
        chartPrimary: Color(hex: 0x357CB5),
        success: Color(hex: 0x18794E),
        warning: Color(hex: 0xA65321),
        progressTrack: Color(hex: 0xE2E7ED),
        metricNumber: Color(hex: 0x1C1F26),
        selectionThumb: .white,
        backdropTop: Color(hex: 0xE4EDF6),
        backdropMid: Color(hex: 0xF4F7FB),
        backdropBottom: Color(hex: 0xE7EEF4),
        backdropGlowTop: Color(hex: 0x73BDF5, opacity: 0.55),
        backdropGlowBottom: Color(hex: 0xB7EAD4, opacity: 0.50),
        switchTrackOn: Color(hex: 0x2563EB),
        switchTrackOff: Color(hex: 0xD5DBE3),
        switchThumbOn: .white,
        switchThumbOff: .white,
        navSelected: Color(hex: 0x2563EB),
        navIdle: Color(hex: 0x5B626D),
        navHighlight: Color.white.opacity(0.72),
        navBorder: Color.white.opacity(0.90)
    )

    static func resolve(_ colorScheme: ColorScheme) -> TokenPalette {
        colorScheme == .dark ? .dark : .light
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

/// Dynamic-Type-scaling text style tokens matching Compose's `GraphiteTypography`.
struct TokenTextStyle: Sendable, Hashable {
    let baseSize: CGFloat
    let lineHeight: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let relativeTo: Font.TextStyle

    static let headlineSmall = TokenTextStyle(
        baseSize: 24,
        lineHeight: 32,
        weight: .semibold,
        design: .default,
        relativeTo: .title2
    )

    static let titleMedium = TokenTextStyle(
        baseSize: 16,
        lineHeight: 24,
        weight: .semibold,
        design: .default,
        relativeTo: .headline
    )

    static let bodyMedium = TokenTextStyle(
        baseSize: 14,
        lineHeight: 20,
        weight: .regular,
        design: .default,
        relativeTo: .subheadline
    )

    static let bodySmall = TokenTextStyle(
        baseSize: 12,
        lineHeight: 18,
        weight: .regular,
        design: .default,
        relativeTo: .caption
    )

    static let displaySmall = TokenTextStyle(
        baseSize: 36,
        lineHeight: 44,
        weight: .semibold,
        design: .monospaced,
        relativeTo: .largeTitle
    )

    static let titleLarge = TokenTextStyle(
        baseSize: 22,
        lineHeight: 28,
        weight: .semibold,
        design: .monospaced,
        relativeTo: .title2
    )

    func with(weight: Font.Weight? = nil, design: Font.Design? = nil) -> TokenTextStyle {
        TokenTextStyle(
            baseSize: baseSize,
            lineHeight: lineHeight,
            weight: weight ?? self.weight,
            design: design ?? self.design,
            relativeTo: relativeTo
        )
    }
}

private struct ScaledTokenFontModifier: ViewModifier {
    let style: TokenTextStyle
    @ScaledMetric private var scaledSize: CGFloat

    init(style: TokenTextStyle) {
        self.style = style
        self._scaledSize = ScaledMetric(wrappedValue: style.baseSize, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        let extraLineSpacing = max(0, (style.lineHeight - style.baseSize * 1.2) * (scaledSize / style.baseSize))
        content
            .font(.system(size: scaledSize, weight: style.weight, design: style.design))
            .lineSpacing(extraLineSpacing)
    }
}

extension View {
    func tokenFont(_ style: TokenTextStyle) -> some View {
        modifier(ScaledTokenFontModifier(style: style))
    }
}

/// Shared spacing constants matching Android's layout rhythm.
enum TokenSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 20
    static let pageHorizontal: CGFloat = 16
    static let pageTop: CGFloat = 28
    static let pageBottom: CGFloat = 108
}

/// Corner radii matching Android's `GraphiteShapes` and glass surfaces.
enum TokenRadius {
    static let extraSmall: CGFloat = 10
    static let small: CGFloat = 10
    static let medium: CGFloat = 14
    static let large: CGFloat = 18
    static let control: CGFloat = 24
    static let capsuleButton: CGFloat = 25
    static let panel: CGFloat = 28
}

/// SF Symbol mapping for Android's vector drawables.
enum TokenIcon {
    static let back = "chevron.left"
    static let share = "square.and.arrow.up"
    static let settings = "gearshape"
    static let navOverview = "house.fill"
    static let navTools = "square.grid.2x2.fill"
    static let navModels = "sparkle"
    static let navAnalysis = "chart.bar.fill"
}

/// Root theme container that sets the default foreground style and optional appearance override.
struct TokenMonitorTheme<Content: View>: View {
    let theme: AppTheme
    let content: () -> Content

    @Environment(\.colorScheme) private var systemColorScheme

    init(theme: AppTheme = .system, @ViewBuilder content: @escaping () -> Content) {
        self.theme = theme
        self.content = content
    }

    private var effectiveColorScheme: ColorScheme {
        theme.colorScheme ?? systemColorScheme
    }

    var body: some View {
        let palette = TokenPalette.resolve(effectiveColorScheme)
        content()
            .foregroundStyle(palette.onSurface)
            .tint(palette.primary)
            .environment(\.colorScheme, effectiveColorScheme)
            .preferredColorScheme(theme.colorScheme)
    }
}

/// Localized display helpers ported from Android's `RemoteApp.kt` and `DisplaySettings.kt`.
enum TokenFormatting {
    static func localizedFormat(_ key: String, _ arguments: CVarArg...) -> String {
        let format = String(localized: String.LocalizationValue(key))
        return String(format: format, locale: .current, arguments: arguments)
    }

    static func providerName(_ id: String) -> String {
        guard let first = id.first else { return id }
        let lead = first.isLowercase ? String(first).localizedCapitalized : String(first)
        return lead + id.dropFirst()
    }

    static func usageLabel(id: String, isModel: Bool) -> String {
        if id == unattributedId {
            return String(localized: "unattributed")
        }
        return isModel ? id : providerName(id)
    }

    static func windowLabel(_ window: LimitWindow) -> String {
        let trimmedLabel = window.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmedLabel.isEmpty ? window.kind : window.label
        guard label.caseInsensitiveCompare(window.kind) == .orderedSame else {
            return label
        }
        switch window.kind.lowercased() {
        case "session": return String(localized: "window_session")
        case "daily": return String(localized: "window_daily")
        case "weekly": return String(localized: "window_weekly")
        case "billing": return String(localized: "window_billing")
        default: return label
        }
    }

    static func remainingPercent(_ percentLeft: Int) -> String {
        localizedFormat("remaining_percent", Int64(percentLeft))
    }

    static func resets(_ formattedDate: String) -> String {
        localizedFormat("resets", formattedDate)
    }

    static func duration(milliseconds ms: Int) -> String {
        let minutes = max(ms / 60_000, 0)
        let hours = minutes / 60
        let remain = minutes % 60
        if hours <= 0 {
            return localizedFormat("duration_minutes", Int64(minutes))
        }
        if remain == 0 {
            return localizedFormat("duration_hours", Int64(hours))
        }
        return localizedFormat("duration_hours_minutes", Int64(hours), Int64(remain))
    }

    static func age(milliseconds ageMs: Int) -> String {
        let minutes = ageMs / 60_000
        if minutes < 1 {
            return String(localized: "age_now")
        }
        if minutes < 60 {
            return localizedFormat("age_minutes", Int64(minutes))
        }
        if minutes < 60 * 48 {
            return localizedFormat("age_hours", Int64(minutes / 60))
        }
        return localizedFormat("age_days", Int64(minutes / (60 * 24)))
    }

    static func isoTimestamp(_ iso: String) -> String? {
        let withFractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let plain = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        guard let date = (try? withFractional.parse(iso)) ?? (try? plain.parse(iso)) else {
            return nil
        }
        return date.formatted(date: .numeric, time: .shortened)
    }
}

private struct ThemeSwatchPreview: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                Text("app_name")
                    .tokenFont(.headlineSmall)
                Text(verbatim: Format.groupedTokens(PreviewData.snapshot.today.totalTokens))
                    .tokenFont(.displaySmall)
                    .foregroundStyle(palette.metricNumber)
                Text(verbatim: Format.costUsd(PreviewData.snapshot.month.costUsd))
                    .tokenFont(.titleLarge)
                    .foregroundStyle(palette.metricNumber)
                Text("Section heading")
                    .tokenFont(.titleMedium)
                Text("Body medium copy with Dynamic Type support.")
                    .tokenFont(.bodyMedium)
                Text("Body small caption")
                    .tokenFont(.bodySmall)
                    .foregroundStyle(palette.onSurfaceVariant)
                HStack(spacing: TokenSpacing.md) {
                    swatch("Primary", palette.primary)
                    swatch("Chart", palette.chartPrimary)
                    swatch("Success", palette.success)
                    swatch("Warn", palette.warning)
                    swatch("Error", palette.error)
                }
            }
            .padding(TokenSpacing.xl)
        }
        .background(palette.background)
    }

    private func swatch(_ name: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Circle().fill(color).frame(width: 28, height: 28)
            Text(name).tokenFont(.bodySmall)
        }
    }
}

#Preview("Theme — Light") {
    TokenMonitorTheme(theme: .light) {
        ThemeSwatchPreview()
    }
}

#Preview("Theme — Dark") {
    TokenMonitorTheme(theme: .dark) {
        ThemeSwatchPreview()
    }
}
