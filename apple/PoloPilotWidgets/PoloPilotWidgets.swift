import ActivityKit
import PoloCore
import SwiftUI
import WidgetKit

@main
struct PoloPilotWidgetBundle: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
        TripWidget()
        CarWidget()
        StartTripControl()
        RefuelControl()
        ParkingControl()
    }
}

private struct ActivityTripView: View {
    @Environment(\.activityFamily) private var family
    let status: TripStatus
    let isStale: Bool

    var body: some View {
        if family == .small {
            CompactTripView(status: status, isStale: isStale)
        } else {
            LockScreenTripView(status: status, isStale: isStale)
        }
    }
}

struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripAttributes.self) { context in
            ActivityTripView(status: context.state, isStale: context.isStale)
                .activityBackgroundTint(.nightDark)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "polopilot://rit"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LockScreenTripView(status: context.state, isStale: context.isStale)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).foregroundStyle(context.state.accent).environment(\.colorScheme, .dark)
            } compactTrailing: {
                Text(context.state.rangeText ?? context.state.kmText).font(.caption.bold()).monospacedDigit()
            } minimal: {
                Image(systemName: context.state.symbol).foregroundStyle(context.state.accent).environment(\.colorScheme, .dark)
            }
            .widgetURL(URL(string: "polopilot://rit"))
            .keylineTint(.pilot)
        }
        // Dit formaat gebruikt CarPlay op het dashboard.
        .supplementalActivityFamilies([.small])
    }
}

struct TripEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    var isStale: Bool {
        guard let status = snapshot.status, !status.isPaused else { return false }
        return date.timeIntervalSince(status.updatedAt) > 20 * 60
    }
}

struct TripProvider: TimelineProvider {
    func placeholder(in context: Context) -> TripEntry { TripEntry(date: .now, snapshot: WidgetSnapshot()) }

    func getSnapshot(in context: Context, completion: @escaping (TripEntry) -> Void) {
        completion(TripEntry(date: .now, snapshot: SharedStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TripEntry>) -> Void) {
        let snapshot = SharedStore.load(), now = Date()
        var entries = [TripEntry(date: now, snapshot: snapshot)]
        // Na middernacht kan de maand of de APK-stand anders zijn.
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))
        if let status = snapshot.status, !status.isPaused {
            // Komt er geen nieuwe stand, dan herkent de bestuurder de oude aan het tijdstip.
            entries.append(TripEntry(date: max(now, status.updatedAt).addingTimeInterval(21 * 60), snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: tomorrow.map { .after($0) } ?? .never))
    }
}

struct TripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStore.widgetKind, provider: TripProvider()) { entry in
            TripWidgetView(snapshot: entry.snapshot, isStale: entry.isStale)
                .containerBackground(Color.nightDark, for: .widget)
                .widgetURL(URL(string: "polopilot://rit"))
        }
        .configurationDisplayName("Rit")
        .description("Je volgende pauze en het geschatte bereik, ook in CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}

private struct CarWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var systemScheme
    let entry: TripEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { Color.night.environment(\.colorScheme, scheme) }
            .widgetURL(URL(string: entry.snapshot.status == nil ? "polopilot://auto" : "polopilot://rit"))
    }

    /// Het thema van de app. Op het toegangsscherm kiest iOS zelf.
    private var scheme: ColorScheme {
        (entry.snapshot.theme.flatMap(AppTheme.init) ?? .dark).colorScheme ?? systemScheme
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular: CarCircularView(snapshot: entry.snapshot)
        case .accessoryRectangular: CarRectangularView(snapshot: entry.snapshot, now: entry.date, isStale: entry.isStale)
        case .accessoryInline: CarInlineView(snapshot: entry.snapshot)
        case .systemLarge: CarLargeView(snapshot: entry.snapshot, now: entry.date, isStale: entry.isStale).environment(\.colorScheme, scheme)
        default: CarMediumView(snapshot: entry.snapshot, now: entry.date, isStale: entry.isStale).environment(\.colorScheme, scheme)
        }
    }
}

struct CarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStore.carWidgetKind, provider: TripProvider()) { CarWidgetView(entry: $0) }
            .configurationDisplayName("Auto")
            .description("Je rit, kilometerstand, geschat bereik en wat eraan komt.")
            .supportedFamilies([.systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
