import SwiftUI
import TokenMonitorCore

/// Translucent frosted glass container ported from Android's `SoftGlass.kt`.
struct SoftGlass<S: InsettableShape, Content: View>: View {
    let shape: S
    let veil: Double
    let blur: Bool
    let strokeColor: Color?
    let strokeWidth: CGFloat
    let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    init(
        shape: S,
        veil: Double = 0.72,
        blur: Bool = false,
        strokeColor: Color? = nil,
        strokeWidth: CGFloat = 0.5,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.shape = shape
        self.veil = veil
        self.blur = blur
        self.strokeColor = strokeColor
        self.strokeWidth = strokeWidth
        self.content = content
    }

    var body: some View {
        let dark = colorScheme == .dark
        let frost = min(max(veil, 0.22), 0.42)
        let tint = dark ? Color.black.opacity(frost) : Color.white.opacity(frost)
        let stroke = strokeColor ?? (dark ? Color.white.opacity(0.14) : Color.white.opacity(0.72))

        content()
            .background {
                ZStack {
                    if blur {
                        shape.fill(.ultraThinMaterial)
                    }
                    shape.fill(tint)
                }
            }
            .overlay {
                shape.strokeBorder(stroke, lineWidth: strokeWidth)
            }
            .clipShape(shape)
    }
}

extension SoftGlass where S == RoundedRectangle {
    init(
        cornerRadius: CGFloat = TokenRadius.panel,
        veil: Double = 0.72,
        blur: Bool = false,
        strokeColor: Color? = nil,
        strokeWidth: CGFloat = 0.5,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            veil: veil,
            blur: blur,
            strokeColor: strokeColor,
            strokeWidth: strokeWidth,
            content: content
        )
    }
}

/// Full-screen ambient gradient backdrop with subtle radial glows and optional top status-bar fade,
/// ported from Android's `AppBackdrop`.
struct AppBackdrop<Content: View>: View {
    let fade: Bool
    let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    init(fade: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.fade = fade
        self.content = content
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)

        ZStack {
            ZStack {
                LinearGradient(
                    colors: [palette.backdropTop, palette.backdropMid, palette.backdropBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [palette.backdropGlowTop, .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: 170
                )
                .frame(width: 340, height: 340)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .offset(x: 90, y: -80)

                RadialGradient(
                    colors: [palette.backdropGlowBottom, .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: 150
                )
                .frame(width: 300, height: 300)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .offset(x: -80, y: 30)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(palette.onSurface)
        .overlay(alignment: .top) {
            if fade {
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [palette.backdropTop, palette.backdropTop.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: proxy.safeAreaInsets.top + 16)
                    .offset(y: -proxy.safeAreaInsets.top)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// Standard 28pt rounded glass card surface ported from Android's `GraphitePanel`.
struct GraphitePanel<Content: View>: View {
    let blur: Bool
    let content: () -> Content

    init(blur: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.blur = blur
        self.content = content
    }

    var body: some View {
        SoftGlass(cornerRadius: TokenRadius.panel, veil: 1.0, blur: blur) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Tab descriptor for `SystemGlassNav`.
struct GlassNavItem: Identifiable, Sendable, Hashable {
    let id: Int
    let systemImage: String
    let labelKey: String

    static let defaultTabs: [GlassNavItem] = [
        GlassNavItem(id: 0, systemImage: TokenIcon.navOverview, labelKey: "nav_home"),
        GlassNavItem(id: 1, systemImage: TokenIcon.navTools, labelKey: "nav_tools"),
        GlassNavItem(id: 2, systemImage: TokenIcon.navModels, labelKey: "nav_models"),
        GlassNavItem(id: 3, systemImage: TokenIcon.navAnalysis, labelKey: "nav_analysis"),
    ]
}

/// Floating frosted-glass bottom navigation capsule ported from Android's `SystemGlassNav`.
struct SystemGlassNav: View {
    let items: [GlassNavItem]
    let selected: Int
    let visible: Bool
    let onSelect: (Int) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var scaledBarHeight: CGFloat = 62

    init(
        items: [GlassNavItem] = GlassNavItem.defaultTabs,
        selected: Int,
        visible: Bool = true,
        onSelect: @escaping (Int) -> Void
    ) {
        self.items = items
        self.selected = selected
        self.visible = visible
        self.onSelect = onSelect
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let barHeight = min(max(scaledBarHeight, 62), 76)

        SoftGlass(
            shape: Capsule(),
            veil: colorScheme == .dark ? 0.34 : 0.36,
            blur: true,
            strokeColor: palette.navBorder,
            strokeWidth: 1.0
        ) {
            SelectionCapsule(
                selected: selected,
                count: items.count,
                color: palette.navHighlight
            ) {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let isSelected = index == selected
                        let tint = isSelected ? palette.navSelected : palette.navIdle
                        Button {
                            onSelect(index)
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: item.systemImage)
                                    .font(.system(size: 18, weight: .medium))
                                    .frame(width: 22, height: 22)
                                Text(LocalizedStringKey(item.labelKey))
                                    .tokenFont(.bodySmall.with(weight: isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .foregroundStyle(tint)
                            .padding(.horizontal, 2)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .animation(Motion.tween(Motion.fadeDuration, reduceMotion: reduceMotion), value: isSelected)
                        }
                        .buttonStyle(PressScaleButtonStyle())
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
            .padding(4)
        }
        .frame(maxWidth: .infinity)
        .frame(height: barHeight)
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
        .opacity(visible ? 1 : 0)
        .offset(y: visible ? 0 : barHeight * 0.25)
        .animation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion), value: visible)
        .allowsHitTesting(visible)
        .accessibilityHidden(!visible)
    }
}

private struct SystemGlassNavPreview: View {
    @State private var selected = 0
    @State private var visible = true

    var body: some View {
        AppBackdrop {
            VStack {
                Spacer()
                QuietAction(label: visible ? String(localized: "close") : String(localized: "nav_home")) {
                    visible.toggle()
                }
                Spacer()
                SystemGlassNav(selected: selected, visible: visible) { index in
                    selected = index
                }
            }
        }
    }
}

#Preview("AppBackdrop — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            VStack {
                Text("nav_home").tokenFont(.headlineSmall)
            }
        }
    }
}

#Preview("AppBackdrop — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            VStack {
                Text("nav_home").tokenFont(.headlineSmall)
            }
        }
    }
}

#Preview("SoftGlass & GraphitePanel — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            VStack(spacing: TokenSpacing.lg) {
                GraphitePanel(blur: true) {
                    VStack(alignment: .leading, spacing: TokenSpacing.xs) {
                        Text("usage_total").tokenFont(.bodySmall)
                        Text(verbatim: Format.groupedTokens(PreviewData.snapshot.today.totalTokens))
                            .tokenFont(.displaySmall)
                    }
                    .padding(TokenSpacing.xl)
                }
                GraphitePanel {
                    Text("quota_summary")
                        .tokenFont(.titleMedium)
                        .padding(TokenSpacing.xl)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("SoftGlass & GraphitePanel — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            VStack(spacing: TokenSpacing.lg) {
                GraphitePanel(blur: true) {
                    VStack(alignment: .leading, spacing: TokenSpacing.xs) {
                        Text("usage_total").tokenFont(.bodySmall)
                        Text(verbatim: Format.groupedTokens(PreviewData.snapshot.today.totalTokens))
                            .tokenFont(.displaySmall)
                    }
                    .padding(TokenSpacing.xl)
                }
                GraphitePanel {
                    Text("quota_summary")
                        .tokenFont(.titleMedium)
                        .padding(TokenSpacing.xl)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("SystemGlassNav — Light") {
    TokenMonitorTheme(theme: .light) {
        SystemGlassNavPreview()
    }
}

#Preview("SystemGlassNav — Dark") {
    TokenMonitorTheme(theme: .dark) {
        SystemGlassNavPreview()
    }
}
