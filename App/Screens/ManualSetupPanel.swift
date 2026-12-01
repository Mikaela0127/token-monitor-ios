import SwiftUI
import TokenMonitorCore

/// Collapsible manual Hub URL + shared secret form, ported from Android's `ManualSetup.kt`.
/// Pairing is the primary path; this stays reachable for a Cloudflare Worker or a hub
/// that cannot be discovered on the current network.
struct ManualSetupPanel: View {
    let url: String
    let secret: String
    let busy: Bool
    let error: String?
    let actionLabel: String
    let onUrlChange: (String) -> Void
    let onSecretChange: (String) -> Void
    let onSubmit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: Bool

    init(
        url: String,
        secret: String,
        busy: Bool,
        error: String?,
        actionLabel: String,
        initiallyExpanded: Bool = false,
        onUrlChange: @escaping (String) -> Void,
        onSecretChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        self.url = url
        self.secret = secret
        self.busy = busy
        self.error = error
        self.actionLabel = actionLabel
        self._expanded = State(initialValue: initiallyExpanded)
        self.onUrlChange = onUrlChange
        self.onSecretChange = onSecretChange
        self.onSubmit = onSubmit
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)

        GraphitePanel {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                Button {
                    withAnimation(Motion.tween(Motion.pageDuration, reduceMotion: reduceMotion)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: TokenSpacing.lg) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("manual_setup")
                                .tokenFont(.titleMedium)
                                .foregroundStyle(palette.onSurface)
                            Text("manual_setup_body")
                                .tokenFont(.bodySmall)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: TokenIcon.back)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .rotationEffect(.degrees(expanded ? 90 : -90))
                            .animation(
                                Motion.tween(Motion.pressDuration, reduceMotion: reduceMotion),
                                value: expanded
                            )
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(
                    Text(expanded ? "manual_setup_collapse" : "manual_setup_expand")
                )

                if expanded {
                    VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                        GlassField(
                            value: url,
                            onValueChange: { onUrlChange($0) },
                            label: String(localized: "hub_url")
                        )
                        .keyboardType(.URL)
                        .textContentType(.URL)

                        GlassField(
                            value: secret,
                            onValueChange: { onSecretChange($0) },
                            label: String(localized: "hub_secret"),
                            secret: true,
                            placeholder: String(localized: "secret_keep")
                        )

                        if let error {
                            Text(verbatim: error)
                                .tokenFont(.bodyMedium)
                                .foregroundStyle(palette.error)
                        }

                        CapsuleButton(label: actionLabel, enabled: !busy) {
                            onSubmit()
                        }
                    }
                    .transition(.opacity)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

private struct ManualSetupPanelPreview: View {
    @State private var url = "https://hub.example.com"
    @State private var secret = ""

    var body: some View {
        AppBackdrop {
            ScrollView {
                ManualSetupPanel(
                    url: url,
                    secret: secret,
                    busy: false,
                    error: nil,
                    actionLabel: String(localized: "connect"),
                    initiallyExpanded: true,
                    onUrlChange: { url = $0 },
                    onSecretChange: { secret = $0 },
                    onSubmit: { secret = "" }
                )
                .padding(TokenSpacing.xl)
            }
        }
    }
}

#Preview("ManualSetupPanel — Light") {
    TokenMonitorTheme(theme: .light) {
        ManualSetupPanelPreview()
    }
}

#Preview("ManualSetupPanel — Dark") {
    TokenMonitorTheme(theme: .dark) {
        ManualSetupPanelPreview()
    }
}
