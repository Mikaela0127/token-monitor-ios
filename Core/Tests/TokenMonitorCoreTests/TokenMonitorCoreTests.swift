import Foundation
import Testing
@testable import TokenMonitorCore

@Test func coreVersionIsSet() {
    #expect(!TokenMonitorCore.version.isEmpty)
}

/// Loads a JSON fixture from Tests/TokenMonitorCoreTests/Fixtures.
func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}
