import SwiftUI
import TokenMonitorCore

/// Tools attribution tab screen ported from Android's `Tab.Tools`.
struct ToolsScreen<Model: RemoteModeling>: View {
    let model: Model
    let onSettings: () -> Void

    init(model: Model, onSettings: @escaping () -> Void) {
        self.model = model
        self.onSettings = onSettings
    }

    var body: some View {
        let state = model.state
        let rows = (state.snapshot?.period(state.period).clients ?? []).filter { $0.tokens > 0 }

        AttributionScreen(
            title: String(localized: "nav_tools"),
            snapshot: state.snapshot,
            failure: state.failure,
            period: state.period,
            rows: rows,
            emptyText: String(localized: "empty_clients"),
            nameOf: { TokenFormatting.providerName($0.id) },
            onSettings: { onSettings() },
            onPeriod: { model.selectPeriod($0) },
            onRefresh: { @MainActor in
                await performRemoteRefresh(self.model)
            }
        )
    }
}

#Preview("Tools — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            ToolsScreen(model: PreviewRemoteModel(), onSettings: {})
        }
    }
}

#Preview("Tools — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            ToolsScreen(model: PreviewRemoteModel(), onSettings: {})
        }
    }
}
