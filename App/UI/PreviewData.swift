import Foundation
import TokenMonitorCore

/// Sample payloads for `#Preview` blocks, parsed through `StatsParser` from realistic hub JSON.
enum PreviewData {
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
              },
              "clientModels": {
                "claude": {
                  "claude-opus-4-6": 620000,
                  "claude-sonnet-4-6": 154567
                },
                "codex": {
                  "gpt-5.5": 400000
                }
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
          "limits": {
            "updatedAt": "2026-05-18T18:00:00.000Z",
            "providers": [
              {
                "provider": "codex",
                "accountKey": "sha256:abc",
                "status": "ok",
                "stale": false,
                "planLabel": "Plus",
                "windows": [
                  {
                    "kind": "session",
                    "label": "session",
                    "usedPercent": 42,
                    "resetsAt": "2026-05-18T21:00:00.000Z"
                  },
                  {
                    "kind": "weekly",
                    "label": "weekly",
                    "usedPercent": 86,
                    "showMeter": true,
                    "resetsAt": "2026-05-24T00:00:00.000Z"
                  }
                ]
              },
              {
                "provider": "deepseek",
                "accountLabel": "API",
                "status": "ok",
                "stale": false,
                "windows": [
                  {
                    "metric": "credits",
                    "label": "Balance",
                    "remaining": 12.5,
                    "currency": "CNY",
                    "showMeter": false
                  }
                ]
              },
              {
                "provider": "claude",
                "planLabel": "Max",
                "status": "ok",
                "stale": false,
                "windows": [
                  {
                    "kind": "session",
                    "usedPercent": 28,
                    "showMeter": false
                  }
                ]
              }
            ]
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
            },
            {
              "deviceId": "studio",
              "hostname": "mac-studio-workstation.local",
              "stale": true,
              "ageMs": 7200000,
              "periods": {
                "today": { "totalTokens": 400000 },
                "month": { "totalTokens": 36500000 },
                "allTime": { "totalTokens": 14000000000 }
              }
            }
          ],
          "historyPreview": {
            "daily": [
              { "date": "2026-05-05", "tokens": 920000, "cost": 1.10 },
              { "date": "2026-05-06", "tokens": 1450000, "cost": 1.85 },
              { "date": "2026-05-07", "tokens": 640000, "cost": 0.72 },
              { "date": "2026-05-08", "tokens": 2100000, "cost": 2.95 },
              { "date": "2026-05-09", "tokens": 0, "cost": 0.0 },
              { "date": "2026-05-11", "tokens": 1780000, "cost": 2.40 },
              { "date": "2026-05-12", "tokens": 3400000, "cost": 4.80 },
              { "date": "2026-05-13", "tokens": 2850000, "cost": 3.90 },
              { "date": "2026-05-14", "tokens": 1950000, "cost": 2.60 },
              { "date": "2026-05-15", "tokens": 4120000, "cost": 5.40 },
              { "date": "2026-05-16", "tokens": 1620000, "cost": 2.15 },
              { "date": "2026-05-17", "tokens": 980000, "cost": 1.30 }
            ],
            "monthly": [
              { "month": "2025-12", "tokens": 48000000, "cost": 68.0 },
              { "month": "2026-01", "tokens": 64000000, "cost": 92.5 },
              { "month": "2026-02", "tokens": 71000000, "cost": 104.2 },
              { "month": "2026-03", "tokens": 89000000, "cost": 128.0 },
              { "month": "2026-04", "tokens": 112000000, "cost": 164.8 },
              { "month": "2026-05", "tokens": 98500000, "cost": 142.5 }
            ],
            "summary": {
              "totalTokens": 42000000000,
              "totalCost": 1280.40,
              "activeDays": 148,
              "currentStreak": 19,
              "peakDayTokens": 18500000,
              "favoriteModel": "claude-opus-4-6",
              "messages": 12480,
              "activeTimeMs": 495000000
            }
          }
        }
        """
    )

    static let singleDeviceSnapshot: StatsSnapshot = parseSample(
        """
        {
          "devices": [
            {
              "deviceId": "macbook",
              "hostname": "macbook.local",
              "stale": false,
              "ageMs": 15000,
              "periods": { "today": { "totalTokens": 834567 } }
            }
          ]
        }
        """
    )

    static let offlineSnapshot: StatsSnapshot = parseSample(
        """
        {
          "devices": [
            {
              "deviceId": "studio",
              "hostname": "mac-studio.local",
              "stale": true,
              "ageMs": 7200000,
              "periods": { "today": { "totalTokens": 400000 } }
            }
          ]
        }
        """
    )

    static let emptySnapshot: StatsSnapshot = parseSample("{}")

    static var meteredWindow: LimitWindow {
        snapshot.providers.first?.windows.first
            ?? LimitWindow(label: "session", kind: "session", usedPercent: 42)
    }

    static var warningWindow: LimitWindow {
        snapshot.providers.first?.windows.dropFirst().first
            ?? LimitWindow(label: "weekly", kind: "weekly", usedPercent: 86)
    }

    static var creditsWindow: LimitWindow {
        snapshot.providers.dropFirst().first?.windows.first
            ?? LimitWindow(label: "Balance", kind: "", remaining: 12.5, currency: "CNY", metric: "credits", showMeter: false)
    }

    static var unmeteredPercentWindow: LimitWindow {
        snapshot.providers.dropFirst(2).first?.windows.first
            ?? LimitWindow(label: "session", kind: "session", usedPercent: 28, showMeter: false)
    }

    static var historySummary: HistorySummary {
        snapshot.history ?? HistorySummary()
    }

    static var dailyBars: [ChartBar] {
        snapshot.daily.map { day in
            ChartBar(value: day.tokens.map(Double.init), caption: shortDayLabel(day.date))
        }
    }

    static var weekdayBars: [ChartBar] {
        let labels = ["M", "T", "W", "T", "F", "S", "S"]
        let values: [Double] = [2_400_000, 3_800_000, 1_900_000, 4_500_000, 3_100_000, 950_000, 1_400_000]
        return zip(labels, values).map { ChartBar(value: $1, caption: $0) }
    }

    private static func shortDayLabel(_ date: String) -> String {
        let parts = date.split(separator: "-")
        if parts.count == 2, let month = Int(parts[1]) {
            return String(month)
        }
        if parts.count >= 3, let month = Int(parts[1]), let day = Int(parts[2]) {
            return "\(month)/\(day)"
        }
        return date
    }

    private static func parseSample(_ json: String) -> StatsSnapshot {
        (try? StatsParser.parse(json, today: referenceDay)) ?? StatsSnapshot()
    }
}
