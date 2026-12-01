import Foundation
import Testing
@testable import TokenMonitorCore

@MainActor
@Suite struct StoredPersistenceTests {
    private func withTempDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TokenMonitorCoreTests.StoredPersistence.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func withPreferences(_ body: (RemotePreferences) throws -> Void) throws {
        let suite = "TokenMonitorCoreTests.StoredPersistence.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(RemotePreferences(defaults: defaults))
    }

    @Test func writingTheSnapshotNotifiesAfterEveryWriteAndDelete() throws {
        try withTempDirectory { directory in try withPreferences { preferences in
            var calls = 0
            let persistence = StoredPersistence(
                preferences: preferences,
                snapshotDirectory: directory,
                deviceName: "iPhone",
                snapshotWritten: { calls += 1 }
            )
            var snapshot = StatsSnapshot()
            snapshot.updatedAt = "2026-11-30T12:00:00.000Z"
            persistence.writeSnapshot(snapshot)
            #expect(calls == 1)
            #expect(persistence.readSnapshot()?.updatedAt == "2026-11-30T12:00:00.000Z")
            persistence.writeSnapshot(nil)
            #expect(calls == 2)
            #expect(persistence.readSnapshot() == nil)
        } }
    }

    @Test func aFailedWriteDoesNotNotify() throws {
        try withTempDirectory { root in try withPreferences { preferences in
            // A regular file where the directory should be: creating the directory fails.
            let blocked = root.appendingPathComponent("blocked")
            try Data("x".utf8).write(to: blocked)
            var calls = 0
            let persistence = StoredPersistence(
                preferences: preferences,
                snapshotDirectory: blocked,
                deviceName: "iPhone",
                snapshotWritten: { calls += 1 }
            )
            persistence.writeSnapshot(StatsSnapshot())
            #expect(calls == 0)
        } }
    }

    @Test func legacyCleanupTreatsATrailingSlashAsTheSameDirectory() throws {
        try withTempDirectory { directory in
            var snapshot = StatsSnapshot()
            snapshot.updatedAt = "2026-11-30T12:00:00.000Z"
            try SnapshotCache(directory: directory).write(snapshot)
            let slashed = URL(fileURLWithPath: directory.path(percentEncoded: false) + "/", isDirectory: false)

            StoredPersistence.removeLegacySnapshot(in: directory, unlessSameAs: slashed)

            #expect(SnapshotCache(directory: directory).read() != nil)
        }
    }

    @Test func legacySnapshotIsRemovedFromTheOldDirectoryOnly() throws {
        try withTempDirectory { root in
            let legacy = root.appendingPathComponent("legacy", isDirectory: true)
            let group = root.appendingPathComponent("group", isDirectory: true)
            var snapshot = StatsSnapshot()
            snapshot.updatedAt = "2026-11-30T12:00:00.000Z"
            try SnapshotCache(directory: legacy).write(snapshot)
            try SnapshotCache(directory: group).write(snapshot)
            let other = legacy.appendingPathComponent("keep.txt")
            try Data("x".utf8).write(to: other)

            StoredPersistence.removeLegacySnapshot(in: legacy, unlessSameAs: group)

            #expect(SnapshotCache(directory: legacy).read() == nil)
            #expect(FileManager.default.fileExists(atPath: other.path(percentEncoded: false)))
            #expect(SnapshotCache(directory: group).read() != nil)
        }
    }

    @Test func legacyCleanupKeepsTheSnapshotWhenBothDirectoriesAreTheSame() throws {
        try withTempDirectory { directory in
            var snapshot = StatsSnapshot()
            snapshot.updatedAt = "2026-11-30T12:00:00.000Z"
            try SnapshotCache(directory: directory).write(snapshot)
            let alias = directory.appendingPathComponent("..", isDirectory: true)
                .appendingPathComponent(directory.lastPathComponent, isDirectory: true)

            StoredPersistence.removeLegacySnapshot(in: directory, unlessSameAs: alias)

            #expect(SnapshotCache(directory: directory).read() != nil)
        }
    }
}
