import SwiftUI
import TokenMonitorCore

/// Timing and scale constants ported from Android's `Motion.kt`.
enum Motion {
    static let pressDuration: Double = 0.12
    static let pageDuration: Double = 0.24
    static let fadeDuration: Double = 0.16
    static let countDuration: Double = 0.36
    static let meterDuration: Double = 0.24
    static let pressScale: CGFloat = 0.97

    static func tween(_ duration: Double, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: duration)
    }

    static func spring(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 1.0)
    }
}

/// Subtle tactile press scale matching Android's `Modifier.pressScale`, honouring Reduce Motion.
struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressScaleBody(configuration: configuration)
    }
}

private struct PressScaleBody: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? Motion.pressScale : 1.0)
            .opacity(configuration.isPressed && reduceMotion ? 0.75 : 1.0)
            .animation(Motion.tween(Motion.pressDuration, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// Sliding pill indicator behind equal-width options, ported from Android's `SelectionCapsule`.
struct SelectionCapsule<Content: View>: View {
    let selected: Int
    let count: Int
    let color: Color
    let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        selected: Int,
        count: Int,
        color: Color,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.selected = selected
        self.count = count
        self.color = color
        self.content = content
    }

    private var clampedIndex: Int {
        min(max(selected, 0), max(count - 1, 0))
    }

    var body: some View {
        ZStack(alignment: .leading) {
            GeometryReader { proxy in
                let cellWidth = count > 0 ? proxy.size.width / CGFloat(count) : proxy.size.width
                Capsule()
                    .fill(color)
                    .frame(width: cellWidth, height: proxy.size.height)
                    .offset(x: cellWidth * CGFloat(clampedIndex))
                    .animation(Motion.spring(reduceMotion: reduceMotion), value: clampedIndex)
            }
            content()
        }
    }
}

private struct RightIndexedGlyph: Identifiable {
    let id: Int
    let symbol: Character
}

/// Digit-rolling text display ported from Android's `RollingText`.
/// Characters are keyed from the right so decimal places stay aligned when length changes;
/// digit-to-digit transitions roll upward unless Reduce Motion is enabled.
struct RollingText: View {
    let text: String
    let style: TokenTextStyle
    let color: Color

    init(text: String, style: TokenTextStyle, color: Color) {
        self.text = text
        self.style = style
        self.color = color
    }

    var body: some View {
        let chars = Array(text)
        let glyphs = chars.enumerated().map { index, symbol in
            RightIndexedGlyph(id: chars.count - index, symbol: symbol)
        }
        HStack(alignment: .center, spacing: 0) {
            ForEach(glyphs) { glyph in
                RollingGlyph(symbol: glyph.symbol, style: style, color: color)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
    }
}

private struct RollingGlyph: View {
    let symbol: Character
    let style: TokenTextStyle
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Character
    @State private var incoming: Character?
    @State private var progress: CGFloat = 0

    init(symbol: Character, style: TokenTextStyle, color: Color) {
        self.symbol = symbol
        self.style = style
        self.color = color
        self._shown = State(initialValue: symbol)
    }

    private var sizingSample: String {
        (symbol.isASCII && symbol.isNumber) || (shown.isASCII && shown.isNumber) ? "0" : String(symbol)
    }

    var body: some View {
        Text(verbatim: sizingSample)
            .tokenFont(style)
            .lineLimit(1)
            .fixedSize()
            .hidden()
            .overlay {
                GeometryReader { proxy in
                    let height = proxy.size.height
                    ZStack {
                        Text(verbatim: String(shown))
                            .tokenFont(style)
                            .foregroundStyle(color)
                            .lineLimit(1)
                            .fixedSize()
                            .offset(y: -progress * height)
                        if let incoming, incoming != shown {
                            Text(verbatim: String(incoming))
                                .tokenFont(style)
                                .foregroundStyle(color)
                                .lineLimit(1)
                                .fixedSize()
                                .offset(y: (1 - progress) * height)
                        }
                    }
                    .frame(width: proxy.size.width, height: height)
                }
            }
            .clipped()
            .task(id: symbol) {
                var snap = Transaction()
                snap.disablesAnimations = true
                guard symbol != shown else {
                    withTransaction(snap) {
                        incoming = nil
                        progress = 0
                    }
                    return
                }
                let canRoll = !reduceMotion && shown.isASCII && shown.isNumber && symbol.isASCII && symbol.isNumber
                guard canRoll else {
                    withTransaction(snap) {
                        shown = symbol
                        incoming = nil
                        progress = 0
                    }
                    return
                }
                withTransaction(snap) {
                    incoming = symbol
                    progress = 0
                }
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: Motion.countDuration)) {
                    progress = 1
                }
                try? await Task.sleep(for: .seconds(Motion.countDuration))
                guard !Task.isCancelled else { return }
                withTransaction(snap) {
                    shown = symbol
                    incoming = nil
                    progress = 0
                }
            }
    }
}

private struct SelectionCapsulePreview: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var selected = 0

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let labels: [LocalizedStringKey] = ["today", "month", "all_time"]
        AppBackdrop {
            VStack {
                SelectionCapsule(selected: selected, count: labels.count, color: palette.selectionThumb) {
                    HStack(spacing: 0) {
                        ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                            Button {
                                selected = index
                            } label: {
                                Text(label)
                                    .tokenFont(.bodyMedium.with(weight: selected == index ? .semibold : .regular))
                                    .foregroundStyle(selected == index ? palette.onSurface : palette.onSurfaceVariant)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 40)
                .padding(4)
                .background(palette.surfaceVariant, in: Capsule())
            }
            .padding(TokenSpacing.xl)
        }
    }
}

private struct RollingTextPreview: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var value = PreviewData.snapshot.today.totalTokens

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        AppBackdrop {
            VStack(spacing: TokenSpacing.xl) {
                RollingText(
                    text: Format.groupedTokens(value),
                    style: .displaySmall,
                    color: palette.metricNumber
                )
                QuietAction(label: String(localized: "retry"), emphasis: true) {
                    value += 14_829
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("SelectionCapsule — Light") {
    TokenMonitorTheme(theme: .light) {
        SelectionCapsulePreview()
    }
}

#Preview("SelectionCapsule — Dark") {
    TokenMonitorTheme(theme: .dark) {
        SelectionCapsulePreview()
    }
}

#Preview("RollingText — Light") {
    TokenMonitorTheme(theme: .light) {
        RollingTextPreview()
    }
}

#Preview("RollingText — Dark") {
    TokenMonitorTheme(theme: .dark) {
        RollingTextPreview()
    }
}
