import Foundation
import SwiftUI
import TokenMonitorCore

/// Persistent storage keys for display preferences owned by the iOS app layer.
enum DisplaySettingsStorage {
    static let appThemeKey = "app_theme"
}

extension TokenTextStyle {
    /// Setup headline scale matching Compose's `MaterialTheme.typography.headlineMedium`.
    static let headlineMedium = TokenTextStyle(
        baseSize: 28,
        lineHeight: 36,
        weight: .semibold,
        design: .default,
        relativeTo: .title
    )
}

/// Localized status and error copy ported from Android's `RemoteApp.kt` and `Pairing.kt`.
enum ScreenMessages {
    static func failureMessage(_ failure: HubFailure?) -> String? {
        switch failure {
        case nil: return nil
        case .unreachable: return String(localized: "failure_unreachable")
        case .unauthorized: return String(localized: "failure_unauthorized")
        case .secretRequired: return String(localized: "failure_secret_required")
        case .hubStopping: return String(localized: "failure_stopping")
        case .malformed: return String(localized: "failure_malformed")
        case .insecure: return String(localized: "failure_insecure")
        }
    }

    static func connectMessage(_ result: ConnectResult?) -> String? {
        switch result {
        case nil, .connected:
            return nil
        case .invalidUrl:
            return String(localized: "invalid_url")
        case .missingSecret:
            return String(localized: "missing_secret")
        case .insecureUrl:
            return String(localized: "insecure_url")
        case .rejected(let failure):
            return failureMessage(failure)
        case .storeFailed:
            return String(localized: "store_failed")
        }
    }

    static func pairingMessage(_ result: LinkPairResult?) -> String? {
        switch result {
        case nil, .paired:
            return nil
        case .invalidCode(let attemptsRemaining):
            if let attemptsRemaining {
                return TokenFormatting.localizedFormat("pair_error_invalid_code", Int64(attemptsRemaining))
            }
            return String(localized: "pair_error_invalid_code_last")
        case .locked:
            return String(localized: "pair_error_locked")
        case .inactive:
            return String(localized: "pair_error_inactive")
        case .expired:
            return String(localized: "pair_error_expired")
        case .badRequest:
            return String(localized: "pair_error_bad_request")
        case .unreachable:
            return String(localized: "pair_error_unreachable")
        case .malformed:
            return String(localized: "pair_error_malformed")
        case .invalidLink:
            return String(localized: "pair_error_invalid_link")
        case .hubMismatch:
            return String(localized: "pair_error_hub_mismatch")
        case .storeFailed:
            return String(localized: "pair_error_store_failed")
        }
    }

    static func providerStatusText(_ status: String) -> String? {
        switch status {
        case "", "ok":
            return nil
        case "unauthorized":
            return String(localized: "status_unauthorized")
        case "rateLimited", "sourceRateLimited":
            return String(localized: "status_rate_limited")
        case "unavailable":
            return String(localized: "status_unavailable")
        case "notConfigured":
            return String(localized: "status_not_configured")
        case "disabled":
            return String(localized: "status_disabled")
        default:
            return String(localized: "status_error")
        }
    }
}

/// Display labels ported from Android's `DisplaySettings.kt`.
enum DisplayFormatting {
    /// "Codex · Plus"; the plan tells two accounts of one provider apart.
    static func providerLabel(_ provider: LimitProvider) -> String {
        [TokenFormatting.providerName(provider.provider), provider.planLabel]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// Date and weekday aggregation helpers ported from Android's `RemoteApp.kt`.
enum AnalysisFormatting {
    struct WeekdayBucket: Sendable, Hashable {
        let label: String
        let tokens: Int
    }

    static func dayLabel(_ date: String) -> String {
        let parts = date.split(separator: "-")
        if parts.count == 2, let month = Int(parts[1]) {
            return String(month)
        }
        guard parts.count >= 3, let month = Int(parts[1]), let day = Int(parts[2]) else {
            return date
        }
        return "\(month)/\(day)"
    }

    static func weekdayBuckets(
        _ daily: [DayUsage],
        calendar: Calendar = .autoupdatingCurrent
    ) -> [WeekdayBucket] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        let firstWeekday = min(max(calendar.firstWeekday, 1), 7)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols.count == 7
            ? calendar.veryShortStandaloneWeekdaySymbols
            : calendar.veryShortWeekdaySymbols

        var totals = Array(repeating: 0, count: 7)
        for day in daily {
            guard let tokens = day.tokens else { continue }
            guard let weekday = isoWeekday(day.date, calendar: gregorian) else { continue }
            let index = (weekday - firstWeekday + 7) % 7
            totals[index] += tokens
        }

        return (0..<7).map { offset in
            let symbolIndex = (firstWeekday - 1 + offset) % 7
            let label = symbolIndex < symbols.count ? symbols[symbolIndex] : ""
            return WeekdayBucket(label: label, tokens: totals[offset])
        }
    }

    private static func isoWeekday(_ raw: String, calendar: Calendar) -> Int? {
        let parts = raw.split(separator: "-")
        guard parts.count >= 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2])
        else { return nil }
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        guard let date = calendar.date(from: components) else { return nil }
        return calendar.component(.weekday, from: date)
    }
}

/// Bridges SwiftUI's async `.refreshable` to `RemoteModeling.refresh()` by waiting for
/// `state.refreshing` to settle (bounded so a stub that never toggles it returns promptly).
@MainActor
func performRemoteRefresh<Model: RemoteModeling>(_ model: Model) async {
    model.refresh()
    await Task.yield()
    guard model.state.refreshing else { return }
    let deadline = ContinuousClock.now + .seconds(15)
    while model.state.refreshing && ContinuousClock.now < deadline && !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(50))
    }
}
