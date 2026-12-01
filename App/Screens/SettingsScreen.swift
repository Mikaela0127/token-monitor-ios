import SwiftUI
import TokenMonitorCore

/// Settings screen ported from Android's `SettingsScreen`, omitting Android-only panels
/// (in-app language picker, Xiaomi island switch, and home-screen widget pinning).
struct SettingsScreen<Model: RemoteModeling>: View {
    let model: Model
    let onDismiss: () -> Void

    @State private var draftUrl: String
    @State private var secret = ""

    init(model: Model, onDismiss: @escaping () -> Void) {
        self.model = model
        self.onDismiss = onDismiss
        self._draftUrl = State(initialValue: model.state.hubUrl)
    }

    var body: some View {
        let state = model.state
        let providers = (state.snapshot?.providers ?? []).inLayoutOrder(state.limitLayout)

        AppBackdrop(fade: false) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TokenSpacing.lg) {
                    PageHeader(
                        title: String(localized: "settings"),
                        onBack: {
                            secret = ""
                            onDismiss()
                        }
                    )

                    if let binding = state.linkBinding {
                        LinkedPanel(binding: binding, busy: state.pairingBusy) {
                            model.forgetLink()
                        }
                    } else {
                        PairingPanel(
                            nearby: state.nearby,
                            discovering: state.discovering,
                            selectedHubId: state.selectedHubId,
                            busy: state.pairingBusy,
                            result: state.pairingResult,
                            onSelectHub: { model.selectHub($0) },
                            onPairCode: { model.pairWithCode($0) },
                            onPairLink: { model.pairWithLink($0) },
                            onStartPairing: { model.startPairing() },
                            onStopPairing: { model.stopPairing() }
                        )
                    }

                    ManualSetupPanel(
                        url: draftUrl,
                        secret: secret,
                        busy: state.busy,
                        error: ScreenMessages.connectMessage(state.connectResult),
                        actionLabel: String(localized: "save"),
                        onUrlChange: { draftUrl = $0 },
                        onSecretChange: { secret = $0 },
                        onSubmit: {
                            let submittedUrl = draftUrl
                            let submittedSecret = secret
                            secret = ""
                            model.connect(url: submittedUrl, secret: submittedSecret)
                        }
                    )

                    ThemePanel {
                        model.displayChanged()
                    }

                    LimitProvidersPanel(
                        providers: providers,
                        layout: state.limitLayout,
                        onVisible: { key, visible in
                            model.setProviderVisible(key: key, visible: visible)
                        },
                        onMove: { key, delta in
                            model.moveProvider(key: key, delta: delta)
                        },
                        onResetOrder: {
                            model.resetProviderOrder()
                        },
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
        .onChange(of: state.hubUrl) { _, newUrl in
            draftUrl = newUrl
        }
        .onDisappear {
            secret = ""
        }
    }
}

#Preview("Settings — Light") {
    TokenMonitorTheme(theme: .light) {
        SettingsScreen(model: PreviewRemoteModel(), onDismiss: {})
    }
}

#Preview("Settings — Dark") {
    TokenMonitorTheme(theme: .dark) {
        SettingsScreen(model: PreviewRemoteModel(), onDismiss: {})
    }
}
