import ActivityKit
import Foundation
import PoloCore
import WidgetKit

/// Houdt de Live Activity en de widget gelijk met de rit. Alle opdrachten lopen na elkaar.
@MainActor
final class LiveTripDisplay {
    private static let renewAfter: TimeInterval = 3 * 3600
    private static let renewReminder: TimeInterval = 7 * 3600

    private let announcer: Announcer
    private let logbook: Logbook
    private var queue: Task<Void, Never>?
    private var lastSignature = ""
    private var lastUpdate = Date.distantPast
    private var lastWidgetSignature = ""
    private var lastWidgetReload = Date.distantPast
    /// Vult de autogegevens en het thema aan, die niets met de rit zelf te maken hebben.
    var completeWidget: @MainActor (WidgetSnapshot) -> WidgetSnapshot = { $0 }

    init(announcer: Announcer, logbook: Logbook) {
        self.announcer = announcer
        self.logbook = logbook
    }

    func show(_ status: TripStatus, tripID: UUID, alert: (title: String, body: String)? = nil, force: Bool = false) {
        saveWidget(WidgetSnapshot(status: status), signature: status.signature, force: force || alert != nil)
        let now = Date()
        guard force || alert != nil || (status.signature != lastSignature && now.timeIntervalSince(lastUpdate) >= 10)
                || now.timeIntervalSince(lastUpdate) >= 5 * 60 else { return }
        lastSignature = status.signature
        lastUpdate = now
        let title = alert?.title, body = alert?.body
        enqueue { [announcer] in
            let isShown = await Self.update(status, tripID: tripID, title: title, body: body)
            // Is de Live Activity weg, dan mag een waarschuwing niet stil verdwijnen.
            if !isShown, let title, let body { announcer.notify(title, body, id: "waarschuwing") }
        }
    }

    /// Start een nieuwe Live Activity als die ontbreekt of te oud wordt. Kan alleen met de app in beeld of via een knop.
    func renew(_ status: TripStatus, tripID: UUID, always: Bool = false) {
        enqueue { [announcer, logbook] in
            guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                logbook.log("live activity staat uit")
                return
            }
            let isFresh = Activity<TripAttributes>.activities.contains {
                $0.attributes.tripID == tripID && Self.isVisible($0) && Date().timeIntervalSince($0.attributes.shownAt) < Self.renewAfter
            }
            guard always || !isFresh else { return }
            guard await Self.replace(status, tripID: tripID) else {
                logbook.log("live activity geweigerd")
                return
            }
            logbook.log("live activity gestart")
            announcer.scheduleRenewal(after: Self.renewReminder)
        }
    }

    func end(last: LastTrip?) {
        lastSignature = ""
        announcer.scheduleRenewal(after: nil)
        saveWidget(WidgetSnapshot(last: last), signature: "", force: true)
        enqueue { await Self.endAll() }
    }

    /// Wacht tot alle opdrachten klaar zijn. Een knop in CarPlay mag de app pas daarna laten slapen.
    func settle() async { await queue?.value }

    /// Na een wijziging buiten de rit om, zoals een tankbeurt of het thema.
    func refreshWidget(_ snapshot: WidgetSnapshot) {
        let new = completeWidget(snapshot)
        guard new != SharedStore.load() else { return }
        SharedStore.save(new)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func saveWidget(_ snapshot: WidgetSnapshot, signature: String, force: Bool) {
        SharedStore.save(completeWidget(snapshot))
        let now = Date()
        // iOS beperkt het aantal verversingen per dag. De Live Activity is de snelle weergave.
        guard force || (signature != lastWidgetSignature && now.timeIntervalSince(lastWidgetReload) >= 5 * 60)
                || now.timeIntervalSince(lastWidgetReload) >= 15 * 60 else { return }
        lastWidgetSignature = signature
        lastWidgetReload = now
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task {
            await previous?.value
            await work()
        }
    }

    private nonisolated static func isVisible(_ activity: Activity<TripAttributes>) -> Bool {
        activity.activityState == .active || activity.activityState == .stale
    }

    private nonisolated static func content(_ status: TripStatus) -> ActivityContent<TripStatus> {
        ActivityContent(state: status, staleDate: status.isPaused ? nil : Date().addingTimeInterval(15 * 60))
    }

    /// Geeft `false` terug als er geen zichtbare Live Activity voor deze rit is.
    private nonisolated static func update(_ status: TripStatus, tripID: UUID, title: String?, body: String?) async -> Bool {
        var isShown = false
        for activity in Activity<TripAttributes>.activities where activity.attributes.tripID == tripID && isVisible(activity) {
            isShown = true
            if let title, let body {
                await activity.update(content(status), alertConfiguration: AlertConfiguration(
                    title: "\(title)", body: "\(body)", sound: .default
                ))
            } else {
                await activity.update(content(status))
            }
        }
        return isShown
    }

    private nonisolated static func replace(_ status: TripStatus, tripID: UUID) async -> Bool {
        let old = Activity<TripAttributes>.activities.map(\.id)
        let attributes = TripAttributes(tripID: tripID, shownAt: Date())
        // Pas opruimen als de nieuwe er staat, zodat een weigering het scherm niet leeg achterlaat.
        guard (try? Activity.request(attributes: attributes, content: content(status))) != nil else { return false }
        for activity in Activity<TripAttributes>.activities where old.contains(activity.id) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return true
    }

    private nonisolated static func endAll() async {
        for activity in Activity<TripAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
