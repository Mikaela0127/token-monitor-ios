import SwiftUI
import TokenMonitorCore
import WidgetKit

/// Home- and lock-screen widgets, ported from Android's `Widgets.kt`.
///
/// The extension reads only the snapshot the app caches in the App Group container
/// (`AppGroup.snapshotDirectory()`). It never touches the Keychain, the hub URL, the
/// shared secret or the device token, and it makes no network requests. The app reloads
/// the timelines whenever it writes the snapshot.
@main
struct TokenMonitorWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        OverviewWidget()
        StripWidget()
        CircleWidget()
    }
}

struct UsageEntry: TimelineEntry {
    let date: Date
    /// nil: the app has not connected yet (or the App Group is unavailable).
    let snapshot: StatsSnapshot?
}

struct UsageProvider: TimelineProvider {
    /// The app reloads the widgets on every new snapshot; this only re-reads the file
    /// now and then in case a reload was missed.
    private static let refresh: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: .now, snapshot: WidgetSample.snapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        // The widget gallery shows sample numbers until the app has cached real ones.
        let cached = Self.readCached()
        completion(UsageEntry(date: .now, snapshot: cached ?? (context.isPreview ? WidgetSample.snapshot : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let now = Date.now
        let entry = UsageEntry(date: now, snapshot: Self.readCached())
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(Self.refresh))))
    }

    private static func readCached() -> StatsSnapshot? {
        guard let directory = AppGroup.snapshotDirectory() else { return nil }
        return SnapshotCache(directory: directory).read()
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "io.github.mikaela0127.tokenmonitor.today", provider: UsageProvider()) { entry in
            UsageWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName(Text("widget_2x2_name"))
        .description(Text("widget_2x2_description"))
        .supportedFamilies([.systemSmall])
    }
}

struct OverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "io.github.mikaela0127.tokenmonitor.overview", provider: UsageProvider()) { entry in
            UsageWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName(Text("widget_4x2_name"))
        .description(Text("widget_4x2_description"))
        .supportedFamilies([.systemMedium])
    }
}

struct StripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "io.github.mikaela0127.tokenmonitor.strip", provider: UsageProvider()) { entry in
            UsageWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName(Text("widget_2x1_name"))
        .description(Text("widget_2x1_description"))
        .supportedFamilies([.accessoryRectangular])
    }
}

struct CircleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "io.github.mikaela0127.tokenmonitor.circle", provider: UsageProvider()) { entry in
            UsageWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName(Text("widget_circle_name"))
        .description(Text("widget_circle_description"))
        .supportedFamilies([.accessoryCircular])
    }
}
