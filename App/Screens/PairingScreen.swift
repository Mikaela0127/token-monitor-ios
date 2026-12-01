import SwiftUI
import TokenMonitorCore

/// "Pair desktop" flow: nearby hubs from mDNS, the 6-digit code shown on the desktop,
/// and a pasted `tokenmonitor://pair` link. Ported from Android's `Pairing.kt`.
struct PairingPanel: View {
    let nearby: [DiscoveredHub]
    let discovering: Bool
    let selectedHubId: String?
    let busy: Bool
    let result: LinkPairResult?
    let onSelectHub: (String) -> Void
    let onPairCode: (String) -> Void
    let onPairLink: (String) -> Void
    let onStartPairing: () -> Void
    let onStopPairing: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var code = ""
    @State private var linkDraft = ""

    init(
        nearby: [DiscoveredHub],
        discovering: Bool,
        selectedHubId: String?,
        busy: Bool,
        result: LinkPairResult?,
        onSelectHub: @escaping (String) -> Void,
        onPairCode: @escaping (String) -> Void,
        onPairLink: @escaping (String) -> Void,
        onStartPairing: @escaping () -> Void,
        onStopPairing: @escaping () -> Void
    ) {
        self.nearby = nearby
        self.discovering = discovering
        self.selectedHubId = selectedHubId
        self.busy = busy
        self.result = result
        self.onSelectHub = onSelectHub
        self.onPairCode = onPairCode
        self.onPairLink = onPairLink
        self.onStartPairing = onStartPairing
        self.onStopPairing = onStopPairing
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let trimmedLink = linkDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        GraphitePanel {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                Text("pair_title")
                    .tokenFont(.titleMedium)
                    .foregroundStyle(palette.onSurface)

                Text("pair_body")
                    .tokenFont(.bodySmall)
                    .foregroundStyle(palette.onSurface)

                Text("nearby_devices")
                    .tokenFont(.bodyMedium.with(weight: .medium))
                    .foregroundStyle(palette.onSurfaceVariant)

                if nearby.isEmpty && discovering {
                    Text("nearby_searching")
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                } else if nearby.isEmpty {
                    Text("nearby_none")
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                } else {
                    VStack(alignment: .leading, spacing: TokenSpacing.xs) {
                        ForEach(nearby, id: \.hubId) { hub in
                            NearbyHubRow(
                                hub: hub,
                                selected: hub.hubId == selectedHubId
                            ) {
                                onSelectHub(hub.hubId)
                            }
                        }
                    }
                }

                GlassField(
                    value: code,
                    onValueChange: { value in
                        code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
                    },
                    label: String(localized: "pairing_code"),
                    placeholder: String(localized: "pairing_code_hint")
                )
                .keyboardType(.numberPad)

                CapsuleButton(
                    label: String(localized: "pair_action"),
                    enabled: !busy && selectedHubId != nil && code.count == 6
                ) {
                    onPairCode(code)
                }

                GlassField(
                    value: linkDraft,
                    onValueChange: { linkDraft = $0 },
                    label: String(localized: "paste_pairing_link")
                )
                .keyboardType(.URL)

                CapsuleButton(
                    label: String(localized: "pair_from_link"),
                    enabled: !busy && !trimmedLink.isEmpty
                ) {
                    onPairLink(trimmedLink)
                }

                if let message = ScreenMessages.pairingMessage(result) {
                    Text(verbatim: message)
                        .tokenFont(.bodyMedium)
                        .foregroundStyle(palette.error)
                }
            }
            .padding(TokenSpacing.xl)
        }
        .onAppear {
            onStartPairing()
        }
        .onDisappear {
            code = ""
            linkDraft = ""
            onStopPairing()
        }
    }
}

/// Passive linked-device card ported from Android's `LinkedPanel`.
struct LinkedPanel: View {
    let binding: HubLinkBinding
    let busy: Bool
    let onForget: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(binding: HubLinkBinding, busy: Bool, onForget: @escaping () -> Void) {
        self.binding = binding
        self.busy = busy
        self.onForget = onForget
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)

        GraphitePanel {
            VStack(alignment: .leading, spacing: TokenSpacing.md) {
                Text("device_link")
                    .tokenFont(.titleMedium)
                    .foregroundStyle(palette.onSurface)

                Text(verbatim: TokenFormatting.localizedFormat("linked_to", binding.hubName))
                    .tokenFont(.bodyMedium.with(weight: .semibold))
                    .foregroundStyle(palette.primary)

                if let address = binding.candidates.first {
                    Text(verbatim: address)
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                QuietAction(
                    label: String(localized: "forget_link"),
                    enabled: !busy
                ) {
                    onForget()
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

private struct NearbyHubRow: View {
    let hub: DiscoveredHub
    let selected: Bool
    let onClick: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let dotColor = selected ? palette.primary : palette.outline

        Button {
            onClick()
        } label: {
            HStack(alignment: .center, spacing: 10) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: hub.hubName)
                        .tokenFont(.bodyMedium.with(weight: .semibold))
                        .foregroundStyle(palette.onSurface)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(verbatim: "\(hub.host):\(hub.port)")
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if selected {
                    Text("selected")
                        .tokenFont(.bodySmall.with(weight: .medium))
                        .foregroundStyle(palette.primary)
                }
            }
            .padding(.horizontal, TokenSpacing.md)
            .padding(.vertical, TokenSpacing.md)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: TokenRadius.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Confirmation dialog shown before pairing with an incoming `tokenmonitor://pair` link,
/// ported from Android's `PairLinkConfirm`. Keeps the hub address on its own bold monospace
/// left-to-right line, isolated from the link's display name.
struct PairLinkConfirmOverlay: View {
    let raw: String
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var confirmed = false

    init(
        raw: String,
        onConfirm: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.raw = raw
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let parsed = parsePairLink(raw)

        Group {
            if let link = parsed {
                let trimmedName = link.hubName.trimmingCharacters(in: .whitespacesAndNewlines)
                let name = trimmedName.isEmpty ? "Token Monitor" : link.hubName

                ZStack {
                    Color.black.opacity(colorScheme == .dark ? 0.6 : 0.35)
                        .ignoresSafeArea()
                        .onTapGesture {
                            onDismiss()
                        }

                    GraphitePanel(blur: true) {
                        VStack(alignment: .leading, spacing: TokenSpacing.xs) {
                            Text("pair_confirm_title")
                                .tokenFont(.headlineSmall)
                                .foregroundStyle(palette.onSurface)
                                .padding(.bottom, TokenSpacing.xs)

                            Text("pair_confirm_body")
                                .tokenFont(.bodyMedium)
                                .foregroundStyle(palette.onSurface)

                            Text("pair_confirm_name")
                                .tokenFont(.bodySmall.with(weight: .medium))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .padding(.top, TokenSpacing.md)

                            // First-strong isolate keeps the link name's directionality contained.
                            Text(verbatim: "\u{2068}\(name)\u{2069}")
                                .tokenFont(.bodyMedium)
                                .foregroundStyle(palette.onSurface)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Text("pair_confirm_address")
                                .tokenFont(.bodySmall.with(weight: .medium))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .padding(.top, TokenSpacing.md)

                            Text(verbatim: "\(link.host):\(link.port)")
                                .tokenFont(.titleMedium.with(weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.onSurface)
                                .environment(\.layoutDirection, .leftToRight)

                            // Pairing also tries the link's other addresses, so show them too.
                            ForEach(link.candidates.filter { $0 != "\(link.host):\(link.port)" }, id: \.self) { address in
                                Text(verbatim: address)
                                    .tokenFont(.bodyMedium.with(design: .monospaced))
                                    .foregroundStyle(palette.onSurface)
                                    .environment(\.layoutDirection, .leftToRight)
                            }

                            HStack(spacing: TokenSpacing.md) {
                                Spacer()
                                QuietAction(label: String(localized: "cancel")) {
                                    onDismiss()
                                }
                                QuietAction(
                                    label: String(localized: "pair_action"),
                                    emphasis: true
                                ) {
                                    guard !confirmed else { return }
                                    confirmed = true
                                    onConfirm()
                                }
                            }
                            .padding(.top, TokenSpacing.lg)
                        }
                        .padding(TokenSpacing.xxl)
                    }
                    .padding(.horizontal, 24)
                }
                .accessibilityAddTraits(.isModal)
            }
        }
        .onChange(of: raw) { _, _ in
            confirmed = false
        }
        .task(id: raw) {
            if parsed == nil {
                onDismiss()
            }
        }
    }
}

/// Standalone screen wrapping the pairing / linked device flow for direct preview or navigation.
struct PairingScreen<Model: RemoteModeling>: View {
    let model: Model
    let onBack: (() -> Void)?

    init(model: Model, onBack: (() -> Void)? = nil) {
        self.model = model
        self.onBack = onBack
    }

    var body: some View {
        let state = model.state

        ScrollView {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                PageHeader(
                    title: String(localized: "pair_title"),
                    onBack: onBack.map { back in { back() } }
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
            }
            .padding(.horizontal, TokenSpacing.pageHorizontal)
            .padding(.top, TokenSpacing.pageTop)
            .padding(.bottom, TokenSpacing.pageBottom)
        }
    }
}

#Preview("Pairing — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            PairingScreen(model: PreviewRemoteModel.unconfigured())
        }
    }
}

#Preview("Pairing — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            PairingScreen(model: PreviewRemoteModel.unconfigured())
        }
    }
}

#Preview("Linked — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            PairingScreen(model: PreviewRemoteModel.linked())
        }
    }
}

#Preview("Linked — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            PairingScreen(model: PreviewRemoteModel.linked())
        }
    }
}
