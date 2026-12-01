import SwiftUI
import TokenMonitorCore

/// Models attribution tab screen ported from Android's `Tab.Models`.
struct ModelsScreen<Model: RemoteModeling>: View {
    let model: Model
    let onSettings: () -> Void

    init(model: Model, onSettings: @escaping () -> Void) {
        self.model = model
        self.onSettings = onSettings
    }

    var body: some View {
        let state = model.state
        let rows = (state.snapshot?.period(state.period).models ?? []).filter { $0.tokens > 0 }

        AttributionScreen(
            title: String(localized: "nav_models"),
            snapshot: state.snapshot,
            failure: state.failure,
            period: state.period,
            rows: rows,
            emptyText: String(localized: "empty_models"),
            nameOf: { TokenFormatting.usageLabel(id: $0.id, isModel: true) },
            onSettings: { onSettings() },
            onPeriod: { model.selectPeriod($0) },
            onRefresh: { @MainActor in
                await performRemoteRefresh(self.model)
            }
        )
    }
}

#Preview("Models — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            ModelsScreen(model: PreviewRemoteModel(), onSettings: {})
        }
    }
}

#Preview("Models — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            ModelsScreen(model: PreviewRemoteModel(), onSettings: {})
        }
    }
}
