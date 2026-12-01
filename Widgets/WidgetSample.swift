import Foundation
import TokenMonitorCore

/// Realistic sample snapshot for widget previews and the WidgetKit gallery, parsed through
/// `StatsParser` from hub JSON so totals, attribution, and the 7-day history stay consistent.
enum WidgetSample {
    private static let referenceDay = LocalDate(year: 2026, month: 5, day: 18)

    static let snapshot: StatsSnapshot = parseSample(
        """
        {
          "updatedAt": "2026-05-18T18:02:19.459Z",
          "staleAfterMs": 600000,
          "periods": {
            "today": {
              "totalTokens": 1234567,
              "costUsd": 1.25,
              "clients": {
                "claude": 834567,
                "codex": 400000
              },
              "clientCosts": {
                "claude": 0.85,
                "codex": 0.40
              },
              "models": {
                "claude-opus-4-6": 620000,
                "gpt-5.5": 400000,
                "claude-sonnet-4-6": 154567
              },
              "modelCosts": {
                "claude-opus-4-6": 0.65,
                "gpt-5.5": 0.40,
                "claude-sonnet-4-6": 0.14
              }
            },
            "month": {
              "totalTokens": 98500000,
              "costUsd": 142.50,
              "clients": {
                "claude": 62000000,
                "codex": 24500000,
                "cursor": 12000000
              },
              "models": {
                "claude-opus-4-6": 51000000,
                "gpt-5.5": 24500000,
                "claude-sonnet-4-6": 18000000,
                "gemini-2.5-pro": 5000000
              }
            },
            "allTime": {
              "totalTokens": 42000000000,
              "costUsd": 1280.40,
              "clients": {
                "claude": 26000000000,
                "codex": 11500000000,
                "cursor": 4500000000
              },
              "models": {
                "claude-opus-4-6": 21000000000,
                "gpt-5.5": 11500000000,
                "claude-sonnet-4-6": 8200000000
              }
            }
          },
          "devices": [
            {
              "deviceId": "macbook",
              "hostname": "macbook.local",
              "stale": false,
              "ageMs": 28000,
              "periods": {
                "today": { "totalTokens": 834567 },
                "month": { "totalTokens": 62000000 },
                "allTime": { "totalTokens": 28000000000 }
              }
            }
          ],
          "historyPreview": {
            "daily": [
              { "date": "2026-05-12", "tokens": 3400000, "cost": 4.80 },
              { "date": "2026-05-13", "tokens": 2850000, "cost": 3.90 },
              { "date": "2026-05-14", "tokens": 1950000, "cost": 2.60 },
              { "date": "2026-05-15", "tokens": 4120000, "cost": 5.40 },
              { "date": "2026-05-16", "tokens": 1620000, "cost": 2.15 },
              { "date": "2026-05-17", "tokens": 980000, "cost": 1.30 }
            ]
          }
        }
        """
    )

    private static func parseSample(_ json: String) -> StatsSnapshot {
        (try? StatsParser.parse(json, today: referenceDay)) ?? StatsSnapshot()
    }
}
