import Foundation
import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../SurfaceStampTest.kt.
@Suite struct SurfaceStampTests {
    private let utc = TimeZone.gmt
    private let device = DeviceSummary(deviceId: "mac", hostname: "mac", stale: false, ageMs: 1_000)

    private var snapshot: StatsSnapshot {
        StatsSnapshot(
            updatedAt: "2026-05-18T01:00:10.000Z",
            today: PeriodSummary(
                totalTokens: 50,
                costUsd: 1.25,
                clients: [ClientUsage(id: "cursor", tokens: 40, costUsd: 1.0)],
                models: [ClientUsage(id: "gpt-5", tokens: 40, costUsd: 1.0)]
            ),
            month: PeriodSummary(totalTokens: 80, costUsd: 2.5),
            providers: [
                LimitProvider(
                    provider: "openai",
                    status: "ok",
                    stale: false,
                    planLabel: "Plus",
                    windows: [LimitWindow(label: "5h", kind: "5h", usedPercent: 10.0)]
                )
            ],
            devices: [device],
            week: [
                DayUsage(date: "2026-05-12", tokens: 10, costUsd: 0.2),
                DayUsage(date: "2026-05-18", tokens: 50, costUsd: 1.25),
            ]
        )
    }

    private func updated(_ base: StatsSnapshot, _ mutate: (inout StatsSnapshot) -> Void) -> StatsSnapshot {
        var copy = base
        mutate(&copy)
        return copy
    }

    @Test func ageWithinTheSameMinuteDoesNotChangeTheStamp() {
        let older = updated(snapshot) { $0.devices[0].ageMs = 90_000 }
        let later = updated(snapshot) { $0.updatedAt = "2026-05-18T01:00:50.000Z" }
        #expect(snapshot.surfaceStamp(zone: utc) == older.surfaceStamp(zone: utc))
        #expect(snapshot.surfaceStamp(zone: utc) == later.surfaceStamp(zone: utc))
    }

    @Test func usageCostWeekAndQuotaChangeTheStamp() {
        let base = snapshot.surfaceStamp(zone: utc)
        #expect(base != updated(snapshot) { $0.today.totalTokens = 51 }.surfaceStamp(zone: utc))
        #expect(base != updated(snapshot) { $0.today.costUsd = 3.0 }.surfaceStamp(zone: utc))
        #expect(base != updated(snapshot) { $0.month.totalTokens = 90 }.surfaceStamp(zone: utc))
        #expect(base != updated(snapshot) { $0.month.costUsd = 4.0 }.surfaceStamp(zone: utc))
        #expect(
            base != updated(snapshot) {
                $0.week = [
                    DayUsage(date: "2026-05-12", tokens: 11, costUsd: 0.2),
                    DayUsage(date: "2026-05-18", tokens: 50, costUsd: 1.25),
                ]
            }.surfaceStamp(zone: utc)
        )
        let raised = updated(snapshot) {
            $0.providers[0].windows = [LimitWindow(label: "5h", kind: "5h", usedPercent: 40.0)]
        }
        #expect(base != raised.surfaceStamp(zone: utc))
        #expect(raised.surfaceStamp(zone: utc).topQuotaPercent == 40)
    }

    @Test func staleAndTopUsageChangeTheStamp() {
        let base = snapshot.surfaceStamp(zone: utc)
        #expect(base != updated(snapshot) { $0.devices[0].stale = true }.surfaceStamp(zone: utc))
        #expect(
            base != updated(snapshot) {
                $0.today.models = [ClientUsage(id: "opus", tokens: 40, costUsd: 1.0)]
            }.surfaceStamp(zone: utc)
        )
        #expect(
            base != updated(snapshot) {
                $0.today.clients = [ClientUsage(id: "codex", tokens: 40, costUsd: 1.0)]
            }.surfaceStamp(zone: utc)
        )
    }

    @Test func aNewMinuteChangesTheStamp() {
        #expect(
            snapshot.surfaceStamp(zone: utc)
                != updated(snapshot) { $0.updatedAt = "2026-05-18T01:01:10.000Z" }.surfaceStamp(zone: utc)
        )
    }

    // MARK: Timezone, rounding and invalid timestamps (not in the Android tests)

    @Test func updatedMinuteRespectsZoneAndRejectsMalformedTimestamps() throws {
        let shanghai = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let stamp = snapshot.surfaceStamp(zone: shanghai)
        #expect(stamp.updatedMinute == "2026-05-18T09:00+08:00[Asia/Shanghai]")

        let noFraction = updated(snapshot) { $0.updatedAt = "2026-05-18T01:00:59Z" }
        #expect(noFraction.surfaceStamp(zone: shanghai).updatedMinute == stamp.updatedMinute)

        let invalid = updated(snapshot) { $0.updatedAt = "not-a-timestamp" }
        #expect(invalid.surfaceStamp(zone: utc).updatedMinute == "")
    }

    @Test func nonFiniteCostNormalizesAndQuotaUsesKotlinRounding() {
        let nonFinite = updated(snapshot) {
            $0.today.costUsd = .nan
            $0.month.costUsd = .infinity
            $0.providers[0].windows = [LimitWindow(label: "5h", kind: "5h", usedPercent: 12.5)]
        }
        let stamp = nonFinite.surfaceStamp(zone: utc)
        #expect(stamp.todayCostUsd == 0.0)
        #expect(stamp.monthCostUsd == 0.0)
        #expect(stamp.topQuotaPercent == 13)
        #expect(stamp == nonFinite.surfaceStamp(zone: utc))
    }
}
