import Foundation
import Testing
import TokenMonitorCore

@Suite struct SnapshotCacheTests {
    private func withTempDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TokenMonitorCoreTests.SnapshotCache.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func sampleSnapshot(updatedAt: String = "2026-11-30T12:00:00.000Z", tokens: Int = 12_345) -> StatsSnapshot {
        StatsSnapshot(
            updatedAt: updatedAt,
            staleAfterMs: 300_000,
            today: PeriodSummary(
                totalTokens: tokens,
                costUsd: 1.25,
                clients: [ClientUsage(id: "claude", tokens: tokens, costUsd: 1.25)],
                models: [ClientUsage(id: "claude-opus-4-6", tokens: tokens, costUsd: 1.25)],
                toolModels: [
                    ToolModelUsage(
                        toolId: "claude",
                        models: [ClientUsage(id: "claude-opus-4-6", tokens: tokens, costUsd: 1.25)]
                    ),
                ]
            ),
            month: PeriodSummary(totalTokens: 50_000, costUsd: 5.5),
            allTime: PeriodSummary(totalTokens: 250_000, costUsd: 25.0),
            providers: [
                LimitProvider(
                    provider: "claude",
                    status: "ok",
                    stale: false,
                    planLabel: "Max",
                    accountKey: "sha256:aa",
                    windows: [
                        LimitWindow(
                            label: "5h",
                            kind: "session",
                            usedPercent: 42.5,
                            resetsAt: "2026-11-30T17:00:00.000Z"
                        ),
                    ]
                ),
                LimitProvider(
                    provider: "deepseek",
                    status: "ok",
                    stale: false,
                    planLabel: "",
                    windows: [
                        LimitWindow(
                            label: "Balance",
                            kind: "credits",
                            remaining: 18.75,
                            currency: "USD",
                            metric: "credits",
                            showMeter: false
                        ),
                    ]
                ),
            ],
            limitsUpdatedAt: "2026-11-30T11:59:00.000Z",
            devices: [
                DeviceSummary(
                    deviceId: "macbook",
                    hostname: "macbook.local",
                    stale: false,
                    ageMs: 1_500,
                    todayTokens: tokens,
                    monthTokens: 50_000,
                    allTimeTokens: 250_000,
                    updatedAt: updatedAt,
                    receivedAt: updatedAt
                ),
            ],
            week: [DayUsage(date: "2026-11-30", tokens: tokens, costUsd: 1.25)],
            daily: [DayUsage(date: "2026-11-30", tokens: tokens, costUsd: 1.25)],
            monthly: [MonthUsage(month: "2026-11", tokens: 50_000, costUsd: 5.5)],
            history: HistorySummary(
                totalTokens: 250_000,
                costUsd: 25.0,
                activeDays: 14,
                currentStreak: 4,
                peakDayTokens: 40_000,
                favoriteModel: "claude-opus-4-6",
                messages: 320,
                activeTimeMs: 7_200_000
            ),
            historyRevision: "rev-1",
            historyDaily: [DayUsage(date: "2026-11-29", tokens: 9_000, costUsd: 0.9)]
        )
    }

    @Test func fileNameMatchesAndroid() throws {
        try withTempDirectory { directory in
            let cache = SnapshotCache(directory: directory)
            #expect(SnapshotCache.fileName == "widget-snapshot.json")
            #expect(cache.fileURL == directory.appendingPathComponent("widget-snapshot.json", isDirectory: false))
        }
    }

    @Test func missingFileOrDirectoryReadsAsNil() throws {
        try withTempDirectory { directory in
            let cache = SnapshotCache(directory: directory)
            #expect(cache.read() == nil)
            try cache.write(nil)
            #expect(cache.read() == nil)

            let missing = SnapshotCache(directory: directory.appendingPathComponent("absent", isDirectory: true))
            #expect(missing.read() == nil)
            try missing.write(nil)
            #expect(missing.read() == nil)
        }
    }

    @Test func roundTripsSnapshotAndMatchesSnapshotJson() throws {
        try withTempDirectory { directory in
            let cache = SnapshotCache(directory: directory)
            let snapshot = sampleSnapshot()

            try cache.write(snapshot)
            let raw = try String(contentsOf: cache.fileURL, encoding: .utf8)
            #expect(raw == SnapshotJson.encode(snapshot))
            #expect(cache.read() == snapshot)
        }
    }

    @Test func overwritesAtomicallyAndCreatesMissingDirectory() throws {
        try withTempDirectory { directory in
            let nested = directory.appendingPathComponent("nested/cache", isDirectory: true)
            let cache = SnapshotCache(directory: nested)
            let first = sampleSnapshot(updatedAt: "2026-11-30T10:00:00.000Z", tokens: 100)
            let second = sampleSnapshot(updatedAt: "2026-11-30T11:00:00.000Z", tokens: 200)

            try cache.write(first)
            #expect(cache.read() == first)

            try cache.write(second)
            #expect(cache.read() == second)

            let entries = try FileManager.default.contentsOfDirectory(atPath: nested.path(percentEncoded: false))
            #expect(entries == [SnapshotCache.fileName])
        }
    }

    @Test func writeNilDeletesCachedFile() throws {
        try withTempDirectory { directory in
            let cache = SnapshotCache(directory: directory)
            try cache.write(sampleSnapshot())
            #expect(FileManager.default.fileExists(atPath: cache.fileURL.path(percentEncoded: false)))

            try cache.write(nil)
            #expect(!FileManager.default.fileExists(atPath: cache.fileURL.path(percentEncoded: false)))
            #expect(cache.read() == nil)

            try cache.write(nil)
            #expect(cache.read() == nil)
        }
    }

    @Test func corruptFilesReadAsNil() throws {
        try withTempDirectory { directory in
            let cache = SnapshotCache(directory: directory)

            for payload in ["", "{broken", "[]", "null", #"{"providers":[{"provider":"claude"}]}"#] {
                try Data(payload.utf8).write(to: cache.fileURL)
                #expect(cache.read() == nil)
            }

            try Data([0xFF, 0xFE, 0x00]).write(to: cache.fileURL)
            #expect(cache.read() == nil)

            try FileManager.default.removeItem(at: cache.fileURL)
            try FileManager.default.createDirectory(at: cache.fileURL, withIntermediateDirectories: true)
            #expect(cache.read() == nil)
        }
    }

    @Test func sendableAcrossTasks() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TokenMonitorCoreTests.SnapshotCache.Sendable.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let cache = SnapshotCache(directory: directory)
        let snapshot = sampleSnapshot()

        try await Task.detached {
            try cache.write(snapshot)
        }.value

        let loaded = await Task.detached {
            cache.read()
        }.value

        #expect(loaded == snapshot)
    }
}
