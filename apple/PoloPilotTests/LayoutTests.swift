import Foundation
import PoloCore
import Testing
@testable import PoloPilot

private func layoutStore() -> TripStore {
    TripStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
}

@MainActor
private func layoutSettings() -> Settings { Settings(defaults: UserDefaults(suiteName: UUID().uuidString)!) }

@MainActor
@Suite struct LayoutTests {
    private func openTrip(hoursAgo: Double) -> Trip {
        var trip = Trip(startedAt: Date().addingTimeInterval(-hoursAgo * 3600))
        trip.endedAt = trip.startedAt.addingTimeInterval(1800)
        trip.gpsMeters = 10_000
        trip.needsReview = true
        return trip
    }

    @Test func allesKloptBewaartDeKeuzesInEenKeer() {
        let store = layoutStore()
        let controller = TripController(store: store, settings: layoutSettings())
        let first = openTrip(hoursAgo: 5), second = openTrip(hoursAgo: 3), later = openTrip(hoursAgo: 1)
        for trip in [first, second, later] { controller.add(trip) }
        #expect(controller.confirmReview([first.id: .business, second.id: .personal]))

        let reloaded = TripController(store: store, settings: layoutSettings()).trips
        #expect(reloaded.first { $0.id == first.id }?.purpose == .business)
        #expect(reloaded.first { $0.id == first.id }?.needsReview == false)
        #expect(reloaded.first { $0.id == second.id }?.needsReview == false)
        // Wat niet in de lijst stond, blijft open.
        #expect(reloaded.first { $0.id == later.id }?.needsReview == true)
    }

    @Test func kaartNogInstellenBlijftWeg() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let settings = Settings(defaults: defaults)
        #expect(!settings.hidesSetup)
        settings.hidesSetup = true
        #expect(Settings(defaults: defaults).hidesSetup)
    }
}
