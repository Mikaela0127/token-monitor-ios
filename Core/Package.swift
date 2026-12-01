// swift-tools-version: 6.0
import PackageDescription

// Platform-independent logic of the iOS viewer: hub response models and parsing, number
// formatting, and the rules for where the hub secret may be sent. No UIKit/SwiftUI here, so
// `swift test` runs it on macOS.
let package = Package(
    name: "TokenMonitorCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TokenMonitorCore", targets: ["TokenMonitorCore"]),
    ],
    targets: [
        .target(name: "TokenMonitorCore"),
        .testTarget(
            name: "TokenMonitorCoreTests",
            dependencies: ["TokenMonitorCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
