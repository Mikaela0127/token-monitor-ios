import SwiftUI
import TokenMonitorCore

/// Single-line text that shrinks down to `minFontSize` before truncating with an ellipsis,
/// ported from Android's `FittedLine`.
struct FittedLine: View {
    let text: String
    let style: TokenTextStyle
    let color: Color
    let minFontSize: CGFloat

    init(
        text: String,
        style: TokenTextStyle,
        color: Color,
        minFontSize: CGFloat = 13
    ) {
        self.text = text
        self.style = style
        self.color = color
        self.minFontSize = minFontSize
    }

    private var minimumScaleFactor: CGFloat {
        let base = max(style.baseSize, 1)
        let floor = min(max(minFontSize, 1), base)
        return floor / base
    }

    var body: some View {
        Text(verbatim: text)
            .tokenFont(style)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(minimumScaleFactor)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Token count that shows the grouped figure when it fits the available width and falls back
/// to the compact figure otherwise, ported from Android's `FittedTokens`.
struct FittedTokens: View {
    let value: Int
    let style: TokenTextStyle
    let color: Color
    let roll: Bool

    init(
        value: Int,
        style: TokenTextStyle,
        color: Color,
        roll: Bool = false
    ) {
        self.value = value
        self.style = style
        self.color = color
        self.roll = roll
    }

    @ViewBuilder
    private func figureView(_ figure: String) -> some View {
        if roll {
            RollingText(text: figure, style: style, color: color)
        } else {
            Text(verbatim: figure)
                .tokenFont(style)
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }

    var body: some View {
        let grouped = Format.groupedTokens(value)
        let compact = Format.compactTokens(value)

        if grouped == compact {
            figureView(grouped)
        } else {
            ViewThatFits(in: .horizontal) {
                figureView(grouped)
                    .fixedSize(horizontal: true, vertical: false)
                figureView(compact)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }
}

/// Quota window meter or credit balance row ported from Android's `WindowRow`.
struct WindowRow: View {
    let window: LimitWindow

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(window: LimitWindow) {
        self.window = window
    }

    private func percentRemaining(_ usedPercent: Double) -> Int {
        guard usedPercent.isFinite else { return 0 }
        return min(max(Int((100.0 - usedPercent).rounded(.toNearestOrAwayFromZero)), 0), 100)
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        VStack(alignment: .leading, spacing: TokenSpacing.sm) {
            Text(verbatim: TokenFormatting.windowLabel(window))
                .tokenFont(.bodyMedium)
                .foregroundStyle(palette.onSurface)

            if let percent = window.usedPercent, window.showMeter {
                let left = percentRemaining(percent)
                let fraction = CGFloat(left) / 100.0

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

                Text(verbatim: TokenFormatting.remainingPercent(left))
                    .tokenFont(.bodySmall)
                    .foregroundStyle(left < 20 ? palette.warning : palette.onSurfaceVariant)
                    .lineLimit(1)
            } else if window.metric == "credits", let money = window.remaining {
                FittedLine(
                    text: Format.amount(money, currency: window.currency),
                    style: .titleLarge,
                    color: palette.metricNumber
                )
            } else if let percent = window.usedPercent {
                let left = percentRemaining(percent)
                Text(verbatim: TokenFormatting.remainingPercent(left))
                    .tokenFont(.bodySmall)
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(1)
            }

            if let resetsAt = window.resetsAt, let formatted = TokenFormatting.isoTimestamp(resetsAt) {
                Text(verbatim: TokenFormatting.resets(formatted))
                    .tokenFont(.bodySmall)
                    .foregroundStyle(palette.onSurfaceVariant)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Attribution row showing a tool or model name, auto-fitting token count, and proportional bar,
/// ported from Android's `UsageAmountRow`.
struct UsageAmountRow: View {
    let name: String
    let tokens: Int
    let total: Int

    @Environment(\.colorScheme) private var colorScheme

    init(name: String, tokens: Int, total: Int) {
        self.name = name
        self.tokens = tokens
        self.total = total
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let numberStyle = TokenTextStyle.bodyMedium.with(weight: .medium, design: .monospaced)
        let grouped = Format.groupedTokens(tokens)
        let compact = Format.compactTokens(tokens)

        GraphitePanel {
            VStack(alignment: .leading, spacing: TokenSpacing.md) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 0) {
                        Text(verbatim: name)
                            .tokenFont(.bodyMedium)
                            .foregroundStyle(palette.onSurface)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: TokenSpacing.lg)
                        Text(verbatim: grouped)
                            .tokenFont(numberStyle)
                            .foregroundStyle(palette.metricNumber)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    HStack(alignment: .center, spacing: 0) {
                        Text(verbatim: name)
                            .tokenFont(.bodyMedium)
                            .foregroundStyle(palette.onSurface)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(minWidth: 48, alignment: .leading)
                        Spacer(minLength: TokenSpacing.lg)
                        Text(verbatim: compact)
                            .tokenFont(numberStyle)
                            .foregroundStyle(palette.metricNumber)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                ShareFractionBar(tokens: tokens, total: total)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

/// Section title plus top 6 ranked `UsageAmountRow` items (or empty state),
/// ported from Android's `RankedBlock`.
struct RankedBlock: View {
    let title: LocalizedStringKey
    let rows: [ClientUsage]
    let total: Int
    let isModel: Bool

    @Environment(\.colorScheme) private var colorScheme

    init(title: LocalizedStringKey, rows: [ClientUsage], total: Int, isModel: Bool = false) {
        self.title = title
        self.rows = rows
        self.total = total
        self.isModel = isModel
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let visible = Array(rows.filter { $0.tokens > 0 }.prefix(6))

        VStack(alignment: .leading, spacing: TokenSpacing.lg) {
            Text(title)
                .tokenFont(.titleMedium)
                .foregroundStyle(palette.onSurface)

            if visible.isEmpty {
                Text("empty_history")
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(palette.onSurfaceVariant)
            } else {
                ForEach(visible, id: \.id) { row in
                    UsageAmountRow(
                        name: TokenFormatting.usageLabel(id: row.id, isModel: isModel),
                        tokens: row.tokens,
                        total: total
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Two-column horizontal layout capping the trailing child to a fraction of the total width
/// (matching Compose's `Modifier.widthIn(max = rowWidth * 0.55f)` in `DeviceRow`).
private struct LeadingTrailingRatioLayout: Layout {
    let spacing: CGFloat
    let trailingMaxFraction: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let totalWidth = proposal.width ?? 320
        let maxTrailing = max(0, totalWidth * trailingMaxFraction)
        let trailingSize = subviews[1].sizeThatFits(ProposedViewSize(width: maxTrailing, height: nil))
        let leadingWidth = max(0, totalWidth - trailingSize.width - spacing)
        let leadingSize = subviews[0].sizeThatFits(ProposedViewSize(width: leadingWidth, height: nil))
        return CGSize(width: totalWidth, height: max(leadingSize.height, trailingSize.height))
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard subviews.count == 2 else { return }
        let maxTrailing = max(0, bounds.width * trailingMaxFraction)
        let trailingSize = subviews[1].sizeThatFits(ProposedViewSize(width: maxTrailing, height: nil))
        let leadingWidth = max(0, bounds.width - trailingSize.width - spacing)

        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: leadingWidth, height: bounds.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.maxX, y: bounds.midY),
            anchor: .trailing,
            proposal: ProposedViewSize(width: maxTrailing, height: nil)
        )
    }
}

/// Device summary card with hostname, freshness status, and period token total,
/// ported from Android's `DeviceRow`.
struct DeviceRow: View {
    let device: DeviceSummary
    let period: PeriodId

    @Environment(\.colorScheme) private var colorScheme

    init(device: DeviceSummary, period: PeriodId) {
        self.device = device
        self.period = period
    }

    private var statusText: String {
        if device.stale {
            let age = device.ageMs.map(TokenFormatting.age)
            return [String(localized: "stale"), age]
                .compactMap { $0 }
                .joined(separator: " · ")
        }
        return String(localized: "live")
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        GraphitePanel {
            LeadingTrailingRatioLayout(spacing: TokenSpacing.lg, trailingMaxFraction: 0.55) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: device.hostname)
                        .tokenFont(.titleMedium)
                        .foregroundStyle(palette.onSurface)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(verbatim: statusText)
                        .tokenFont(.bodySmall)
                        .foregroundStyle(device.stale ? palette.error : palette.success)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                FittedTokens(
                    value: device.tokens(period),
                    style: .titleLarge,
                    color: palette.metricNumber
                )
            }
            .frame(minHeight: 64)
            .padding(TokenSpacing.xl)
        }
    }
}

/// Live device count indicator with status dot, ported from Android's `DeviceStatus`.
struct DeviceStatus: View {
    let snapshot: StatsSnapshot?

    @Environment(\.colorScheme) private var colorScheme

    init(snapshot: StatsSnapshot?) {
        self.snapshot = snapshot
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let devices = snapshot?.devices ?? []
        let live = devices.filter { !$0.stale }

        let (dotColor, message): (Color, String) = {
            if devices.isEmpty {
                return (palette.error, String(localized: "devices_none"))
            }
            if live.isEmpty {
                return (palette.warning, String(localized: "devices_offline"))
            }
            if devices.count == 1, let single = live.first {
                return (palette.success, TokenFormatting.localizedFormat("device_online", single.hostname))
            }
            return (palette.success, TokenFormatting.localizedFormat("devices_online_count", Int64(live.count)))
        }()

        HStack(alignment: .center, spacing: TokenSpacing.sm) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text(verbatim: message)
                .tokenFont(.bodySmall)
                .foregroundStyle(palette.onSurfaceVariant)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

/// Animated hub error banner ported from Android's `FailureText`.
struct FailureText: View {
    let failure: HubFailure?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(failure: HubFailure?) {
        self.failure = failure
    }

    private var messageKey: LocalizedStringKey? {
        switch failure {
        case nil: return nil
        case .unreachable: return "failure_unreachable"
        case .unauthorized: return "failure_unauthorized"
        case .secretRequired: return "failure_secret_required"
        case .hubStopping: return "failure_stopping"
        case .malformed: return "failure_malformed"
        case .insecure: return "failure_insecure"
        }
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        Group {
            if let messageKey {
                Text(messageKey)
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(palette.error)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
        }
        .animation(Motion.tween(Motion.fadeDuration, reduceMotion: reduceMotion), value: failure)
    }
}

#Preview("WindowRow — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            GraphitePanel {
                VStack(spacing: TokenSpacing.lg) {
                    WindowRow(window: PreviewData.meteredWindow)
                    WindowRow(window: PreviewData.warningWindow)
                    WindowRow(window: PreviewData.creditsWindow)
                    WindowRow(window: PreviewData.unmeteredPercentWindow)
                }
                .padding(TokenSpacing.xl)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("WindowRow — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            GraphitePanel {
                VStack(spacing: TokenSpacing.lg) {
                    WindowRow(window: PreviewData.meteredWindow)
                    WindowRow(window: PreviewData.warningWindow)
                    WindowRow(window: PreviewData.creditsWindow)
                    WindowRow(window: PreviewData.unmeteredPercentWindow)
                }
                .padding(TokenSpacing.xl)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("UsageAmountRow & RankedBlock — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            ScrollView {
                VStack(spacing: TokenSpacing.xl) {
                    RankedBlock(
                        title: "by_tool",
                        rows: PreviewData.snapshot.today.clients,
                        total: PreviewData.snapshot.today.totalTokens,
                        isModel: false
                    )
                    RankedBlock(
                        title: "by_model",
                        rows: PreviewData.snapshot.today.models,
                        total: PreviewData.snapshot.today.totalTokens,
                        isModel: true
                    )
                }
                .padding(TokenSpacing.xl)
            }
        }
    }
}

#Preview("UsageAmountRow & RankedBlock — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            ScrollView {
                VStack(spacing: TokenSpacing.xl) {
                    RankedBlock(
                        title: "by_tool",
                        rows: PreviewData.snapshot.today.clients,
                        total: PreviewData.snapshot.today.totalTokens,
                        isModel: false
                    )
                    RankedBlock(
                        title: "by_model",
                        rows: PreviewData.snapshot.today.models,
                        total: PreviewData.snapshot.today.totalTokens,
                        isModel: true
                    )
                }
                .padding(TokenSpacing.xl)
            }
        }
    }
}

#Preview("DeviceRow — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            VStack(spacing: TokenSpacing.lg) {
                ForEach(PreviewData.snapshot.devices, id: \.deviceId) { device in
                    DeviceRow(device: device, period: .allTime)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("DeviceRow — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            VStack(spacing: TokenSpacing.lg) {
                ForEach(PreviewData.snapshot.devices, id: \.deviceId) { device in
                    DeviceRow(device: device, period: .allTime)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("FittedLine & FittedTokens — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            GraphitePanel {
                VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                    FittedLine(
                        text: "claude-opus-4-6-20260518-extended-context",
                        style: .titleLarge.with(design: .default),
                        color: TokenPalette.light.metricNumber
                    )
                    FittedTokens(
                        value: PreviewData.snapshot.today.totalTokens,
                        style: .displaySmall,
                        color: TokenPalette.light.metricNumber,
                        roll: true
                    )
                    FittedTokens(
                        value: PreviewData.snapshot.allTime.totalTokens,
                        style: .titleLarge,
                        color: TokenPalette.light.metricNumber
                    )
                    .frame(maxWidth: 140, alignment: .leading)
                }
                .padding(TokenSpacing.xl)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("FittedLine & FittedTokens — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            GraphitePanel {
                VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                    FittedLine(
                        text: "claude-opus-4-6-20260518-extended-context",
                        style: .titleLarge.with(design: .default),
                        color: TokenPalette.dark.metricNumber
                    )
                    FittedTokens(
                        value: PreviewData.snapshot.today.totalTokens,
                        style: .displaySmall,
                        color: TokenPalette.dark.metricNumber,
                        roll: true
                    )
                    FittedTokens(
                        value: PreviewData.snapshot.allTime.totalTokens,
                        style: .titleLarge,
                        color: TokenPalette.dark.metricNumber
                    )
                    .frame(maxWidth: 140, alignment: .leading)
                }
                .padding(TokenSpacing.xl)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("DeviceStatus & FailureText — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                DeviceStatus(snapshot: PreviewData.snapshot)
                DeviceStatus(snapshot: PreviewData.singleDeviceSnapshot)
                DeviceStatus(snapshot: PreviewData.offlineSnapshot)
                DeviceStatus(snapshot: PreviewData.emptySnapshot)
                FailureText(failure: .unreachable)
                FailureText(failure: .unauthorized)
                FailureText(failure: .insecure)
            }
            .padding(TokenSpacing.xl)
        }
    }
}

#Preview("DeviceStatus & FailureText — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                DeviceStatus(snapshot: PreviewData.snapshot)
                DeviceStatus(snapshot: PreviewData.singleDeviceSnapshot)
                DeviceStatus(snapshot: PreviewData.offlineSnapshot)
                DeviceStatus(snapshot: PreviewData.emptySnapshot)
                FailureText(failure: .unreachable)
                FailureText(failure: .unauthorized)
                FailureText(failure: .insecure)
            }
            .padding(TokenSpacing.xl)
        }
    }
}
