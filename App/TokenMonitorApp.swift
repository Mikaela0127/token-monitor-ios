import SwiftUI
import TokenMonitorCore
import UIKit
import WidgetKit

@main
struct TokenMonitorApp: App {
    @State private var model: HubRepository

    init() {
        let secrets = KeychainSecureStore()
        StoredPersistence.clearSecretsOnFreshInstall(secrets)
        _model = State(initialValue: HubRepository(
            client: HubClient(),
            secrets: secrets,
            persistence: StoredPersistence.standard(
                deviceName: UIDevice.current.name,
                snapshotWritten: { WidgetCenter.shared.reloadAllTimelines() }
            ),
            discovery: BonjourDiscovery()
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}
