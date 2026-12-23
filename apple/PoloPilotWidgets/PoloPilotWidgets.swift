import ActivityKit
import PoloCore
import SwiftUI
import WidgetKit

@main
struct PoloPilotWidgetBundle: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
        TripWidget()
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
                .activityBackgroundTint(.night)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "polopilot://rit"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LockScreenTripView(status: context.state, isStale: context.isStale)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).foregroundStyle(context.state.accent)
            } compactTrailing: {
                Text(context.state.rangeText ?? context.state.kmText).font(.caption.bold()).monospacedDigit()
            } minimal: {
                Image(systemName: context.state.symbol).foregroundStyle(context.state.accent)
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
        if let status = snapshot.status, !status.isPaused {
            // Komt er geen nieuwe stand, dan herkent de bestuurder de oude aan het tijdstip.
            entries.append(TripEntry(date: max(now, status.updatedAt).addingTimeInterval(21 * 60), snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct TripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStore.widgetKind, provider: TripProvider()) { entry in
            TripWidgetView(snapshot: entry.snapshot, isStale: entry.isStale)
                .containerBackground(Color.night, for: .widget)
                .widgetURL(URL(string: "polopilot://rit"))
        }
        .configurationDisplayName("Rit")
        .description("Je volgende pauze en het geschatte bereik, ook in CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}
