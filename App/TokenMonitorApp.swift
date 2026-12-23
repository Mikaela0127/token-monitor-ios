import SwiftUI
import TokenMonitorCore
import UIKit
import WidgetKit

@main
struct TokenMonitorApp: App {
    /// nil only in the Debug screenshot demo, which never builds the real repository, so
    /// it reads no Keychain item and starts no discovery.
    @State private var model: HubRepository?

    init() {
        #if DEBUG
        if ScreenshotDemo.isOn { return }
        #endif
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
            if let model {
                RootView(model: model)
            } else {
                #if DEBUG
                RootView(model: ScreenshotDemo.model)
                #endif
            }
        }
    }
}

#if DEBUG
/// Demo mode for README screenshots, Debug builds only: launch with `-TMScreenshotDemo`
/// (for example `xcrun simctl launch booted <bundle id> -TMScreenshotDemo`). The app then
/// shows `PreviewData` instead of a hub and caches it for the widgets. It makes no network
/// requests and reads no secret.
@MainActor
enum ScreenshotDemo {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-TMScreenshotDemo")

    static let model: PreviewRemoteModel = {
        // Every sample device online, so the screenshots show no "stale" warning.
        var snapshot = PreviewData.snapshot
        snapshot.devices = snapshot.devices.map { device in
            var device = device
            device.stale = false
            return device
        }
        if let directory = AppGroup.snapshotDirectory() {
            try? SnapshotCache(directory: directory).write(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        }
        return PreviewRemoteModel(state: PreviewRemoteModel.seededState(snapshot: snapshot))
    }()
}
#endif
