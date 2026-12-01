import SwiftUI
import TokenMonitorCore

/// Root navigation view ported from Android's `RemoteApp` and `Home`.
/// Manages foreground lifecycle, theme override, setup-vs-home gating, floating glass tab bar,
/// Limits push navigation, Settings overlay, and incoming `tokenmonitor://pair` link confirmation.
struct RootView<Model: RemoteModeling>: View {
    let model: Model
    let pairIntent: String?
    let onPairIntentConsumed: () -> Void

    @AppStorage(DisplaySettingsStorage.appThemeKey) private var appTheme: AppTheme = .system
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lastForeground: Bool?
    @State private var openedPairUrl: String?

    init(
        model: Model,
        pairIntent: String? = nil,
        onPairIntentConsumed: @escaping () -> Void = {}
    ) {
        self.model = model
        self.pairIntent = pairIntent
        self.onPairIntentConsumed = onPairIntentConsumed
    }

    private enum Gate: Equatable {
        case boot
        case setup
        case home
    }

    private var gate: Gate {
        let state = model.state
        if !state.ready { return .boot }
        if !state.configured { return .setup }
        return .home
    }

    private var activePairIntent: String? {
        pairIntent ?? openedPairUrl
    }

    private func consumePairIntent() {
        if pairIntent != nil {
            onPairIntentConsumed()
        } else {
            openedPairUrl = nil
        }
    }

    var body: some View {
        TokenMonitorTheme(theme: appTheme) {
            ZStack {
                AppBackdrop {
                    Group {
                        switch gate {
                        case .boot:
                            Color.clear
                        case .setup:
                            SetupScreen(model: model)
                        case .home:
                            ConfiguredHomeShell(model: model)
                        }
                    }
                    .id(gate)
                    .transition(.opacity)
                    .animation(
                        Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion),
                        value: gate
                    )
                }
                .accessibilityHidden(activePairIntent != nil)

                if let raw = activePairIntent {
                    PairLinkConfirmOverlay(
                        raw: raw,
                        onConfirm: {
                            model.pairWithLink(raw)
                            consumePairIntent()
                        },
                        onDismiss: {
                            consumePairIntent()
                        }
                    )
                    .transition(.opacity)
                    .zIndex(10)
                }
            }
            .animation(
                Motion.tween(Motion.fadeDuration, reduceMotion: reduceMotion),
                value: activePairIntent
            )
        }
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            let active = newPhase == .active
            if lastForeground != active {
                lastForeground = active
                model.onForeground(active)
            }
        }
        .onDisappear {
            if lastForeground == true {
                lastForeground = false
                model.onForeground(false)
            }
        }
        .onOpenURL { url in
            // A link arriving while one is being confirmed is dropped, so the confirmation
            // on screen cannot be swapped for another link under the user's finger.
            if url.scheme?.lowercased() == "tokenmonitor", activePairIntent == nil {
                openedPairUrl = url.absoluteString
            }
        }
    }
}

private struct ConfiguredHomeShell<Model: RemoteModeling>: View {
    let model: Model

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settingsOpen = false
    @State private var limitsOpen = false
    @State private var shareOpen = false

    private var tabTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 8)),
            removal: .opacity.combined(with: .offset(y: -8))
        )
    }

    private var limitsTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 48)),
            removal: .opacity.combined(with: .offset(x: 48))
        )
    }

    private var underLimitsTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: -16)),
            removal: .opacity.combined(with: .offset(x: -16))
        )
    }

    private var coverTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .opacity.combined(with: .offset(y: 16))
    }

    private func openSettings() {
        withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
            settingsOpen = true
        }
    }

    private func closeSettings() {
        withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
            settingsOpen = false
        }
        model.clearConnectResult()
        model.clearPairingResult()
    }

    private func openLimits() {
        withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
            limitsOpen = true
        }
    }

    private func closeLimits() {
        withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
            limitsOpen = false
        }
    }

    private func openShare() {
        withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
            shareOpen = true
        }
    }

    private func closeShare() {
        withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
            shareOpen = false
        }
    }

    private func periodLabel(for period: PeriodId) -> String {
        switch period {
        case .today: return String(localized: "today")
        case .month: return String(localized: "month")
        case .allTime: return String(localized: "all_time")
        }
    }

    var body: some View {
        let state = model.state
        let posters = state.snapshot.map { shareCards($0, period: state.period) } ?? []
        let shareVisible = shareOpen && !posters.isEmpty

        ZStack(alignment: .bottom) {
            ZStack {
                if !limitsOpen {
                    ZStack {
                        tabContent(state.tab, hasPosters: !posters.isEmpty)
                            .id(state.tab)
                            .transition(tabTransition)
                            .animation(
                                Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion),
                                value: state.tab
                            )
                    }
                    .transition(underLimitsTransition)
                }

                if limitsOpen {
                    LimitsScreen(
                        model: model,
                        onSettings: { openSettings() },
                        onBack: { closeLimits() }
                    )
                    .edgeSwipeBack { closeLimits() }
                    .transition(limitsTransition)
                    .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(settingsOpen || shareVisible)

            SystemGlassNav(
                selected: state.tab.rawValue,
                visible: !settingsOpen && !limitsOpen && !shareVisible
            ) { index in
                guard let next = RemoteTab(rawValue: index) else { return }
                withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
                    model.selectTab(next)
                }
            }
            .accessibilityHidden(settingsOpen || shareVisible)

            if shareVisible {
                ShareSheet(
                    cards: posters,
                    periodLabel: periodLabel(for: state.period)
                ) {
                    closeShare()
                }
                .transition(coverTransition)
                .zIndex(2)
            }

            if settingsOpen {
                SettingsScreen(model: model) {
                    closeSettings()
                }
                .edgeSwipeBack { closeSettings() }
                .transition(coverTransition)
                .zIndex(3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: state.connectResult) { _, result in
            if result == .connected && settingsOpen {
                withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
                    settingsOpen = false
                }
                model.clearConnectResult()
            }
        }
        .onChange(of: posters.isEmpty) { _, isEmpty in
            if isEmpty && shareOpen {
                withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
                    shareOpen = false
                }
            }
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: RemoteTab, hasPosters: Bool) -> some View {
        switch tab {
        case .home:
            HomeScreen(
                model: model,
                onSettings: { openSettings() },
                onLimits: { openLimits() },
                onShare: hasPosters ? { openShare() } : nil
            )
        case .tools:
            ToolsScreen(
                model: model,
                onSettings: { openSettings() }
            )
        case .models:
            ModelsScreen(
                model: model,
                onSettings: { openSettings() }
            )
        case .analysis:
            AnalysisScreen(
                model: model,
                onSettings: { openSettings() }
            )
        }
    }
}

#Preview("Root — Light") {
    RootView(model: PreviewRemoteModel())
        .environment(\.colorScheme, .light)
}

#Preview("Root — Dark") {
    RootView(model: PreviewRemoteModel())
        .environment(\.colorScheme, .dark)
}

#Preview("Root Setup — Light") {
    RootView(model: PreviewRemoteModel.unconfigured())
        .environment(\.colorScheme, .light)
}

#Preview("Root Setup — Dark") {
    RootView(model: PreviewRemoteModel.unconfigured())
        .environment(\.colorScheme, .dark)
}
