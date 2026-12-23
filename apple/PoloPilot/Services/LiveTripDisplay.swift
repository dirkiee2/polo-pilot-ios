import ActivityKit
import Foundation
import PoloCore
import WidgetKit

/// Houdt de Live Activity en de widget gelijk met de rit. Alle opdrachten lopen na elkaar.
@MainActor
final class LiveTripDisplay {
    /// iOS beëindigt een Live Activity na 8 uur. Ververs hem ruim daarvoor, als de app in beeld is of bij een pauze.
    private static let renewAfter: TimeInterval = 3 * 3600

    private var queue: Task<Void, Never>?
    private var activityStartedAt: Date?
    private var lastSignature = ""
    private var lastUpdate = Date.distantPast
    private var lastWidgetSignature = ""
    private var lastWidgetReload = Date.distantPast

    func show(_ status: TripStatus, tripID: UUID, alert: (title: String, body: String)? = nil, force: Bool = false) {
        saveWidget(WidgetSnapshot(status: status), signature: status.signature, force: force || alert != nil)
        let now = Date()
        guard force || alert != nil || (status.signature != lastSignature && now.timeIntervalSince(lastUpdate) >= 10)
                || now.timeIntervalSince(lastUpdate) >= 5 * 60 else { return }
        lastSignature = status.signature
        lastUpdate = now
        enqueue { await Self.update(status, tripID: tripID, title: alert?.title, body: alert?.body) }
    }

    /// Start een nieuwe Live Activity als die ontbreekt of te oud wordt. Kan alleen met de app in beeld of via een knop.
    func renew(_ status: TripStatus, tripID: UUID, always: Bool = false) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let running = Activity<TripAttributes>.activities.contains {
            $0.attributes.tripID == tripID && ($0.activityState == .active || $0.activityState == .stale)
        }
        let isFresh = activityStartedAt.map { Date().timeIntervalSince($0) < Self.renewAfter } ?? false
        guard always || !running || !isFresh else { return }
        activityStartedAt = Date()
        lastSignature = status.signature
        lastUpdate = Date()
        enqueue { await Self.replace(status, tripID: tripID) }
    }

    func end(last: LastTrip?) {
        activityStartedAt = nil
        lastSignature = ""
        saveWidget(WidgetSnapshot(last: last), signature: "", force: true)
        enqueue { await Self.endAll() }
    }

    private func saveWidget(_ snapshot: WidgetSnapshot, signature: String, force: Bool) {
        SharedStore.save(snapshot)
        let now = Date()
        // iOS beperkt het aantal verversingen per dag. De Live Activity is de snelle weergave.
        guard force || (signature != lastWidgetSignature && now.timeIntervalSince(lastWidgetReload) >= 5 * 60)
                || now.timeIntervalSince(lastWidgetReload) >= 15 * 60 else { return }
        lastWidgetSignature = signature
        lastWidgetReload = now
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
    }

    private func enqueue(_ work: @escaping @Sendable () async -> Void) {
        let previous = queue
        queue = Task {
            await previous?.value
            await work()
        }
    }

    private nonisolated static func content(_ status: TripStatus) -> ActivityContent<TripStatus> {
        ActivityContent(state: status, staleDate: status.isPaused ? nil : Date().addingTimeInterval(15 * 60))
    }

    private nonisolated static func update(_ status: TripStatus, tripID: UUID, title: String?, body: String?) async {
        for activity in Activity<TripAttributes>.activities where activity.attributes.tripID == tripID {
            if let title, let body {
                await activity.update(content(status), alertConfiguration: AlertConfiguration(
                    title: "\(title)", body: "\(body)", sound: .default
                ))
            } else {
                await activity.update(content(status))
            }
        }
    }

    private nonisolated static func replace(_ status: TripStatus, tripID: UUID) async {
        let old = Activity<TripAttributes>.activities.map(\.id)
        // Pas opruimen als de nieuwe er staat, zodat een weigering het scherm niet leeg achterlaat.
        guard (try? Activity.request(attributes: TripAttributes(tripID: tripID), content: content(status))) != nil else { return }
        for activity in Activity<TripAttributes>.activities where old.contains(activity.id) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private nonisolated static func endAll() async {
        for activity in Activity<TripAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
