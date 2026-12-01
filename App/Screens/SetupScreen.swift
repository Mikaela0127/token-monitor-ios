import SwiftUI
import TokenMonitorCore

/// First-run setup screen shown when `state.configured` is false, ported from Android's `SetupScreen`.
struct SetupScreen<Model: RemoteModeling>: View {
    let model: Model

    @Environment(\.colorScheme) private var colorScheme
    @State private var url = ""
    @State private var secret = ""

    init(model: Model) {
        self.model = model
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let state = model.state

        ScrollView {
            VStack(alignment: .leading, spacing: TokenSpacing.xl) {
                Text("setup_title")
                    .tokenFont(.headlineMedium)
                    .foregroundStyle(palette.onSurface)

                Text("setup_body")
                    .tokenFont(.bodyMedium)
                    .foregroundStyle(palette.onSurface)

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

                ManualSetupPanel(
                    url: url,
                    secret: secret,
                    busy: state.busy,
                    error: ScreenMessages.connectMessage(state.connectResult),
                    actionLabel: String(localized: "connect"),
                    onUrlChange: { url = $0 },
                    onSecretChange: { secret = $0 },
                    onSubmit: {
                        let submittedUrl = url
                        let submittedSecret = secret
                        secret = ""
                        model.connect(url: submittedUrl, secret: submittedSecret)
                    }
                )
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
        }
        .onDisappear {
            secret = ""
        }
    }
}

#Preview("Setup — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            SetupScreen(model: PreviewRemoteModel.unconfigured())
        }
    }
}

#Preview("Setup — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            SetupScreen(model: PreviewRemoteModel.unconfigured())
        }
    }
}
