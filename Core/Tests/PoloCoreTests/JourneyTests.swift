import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)
private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func trip(_ days: Double, km: Double = 100, purpose: TripPurpose = .personal) -> Trip {
    var trip = Trip(purpose: purpose, startedAt: t + days * 86_400)
    trip.endedAt = trip.startedAt + 3600
    trip.gpsMeters = km * 1000
    return trip
}

@Suite struct Reizen {
    @Test func samenvoegenEnSplitsenNemenDeReisMee() {
        let a = UUID(), b = UUID(), c = UUID()
        var journey = Journey(name: "A", tripIDs: [b, c])
        journey.include(a, ifContains: [a, b])
        #expect(journey.tripIDs == [b, c, a])
        journey.include(a, ifContains: [c])
        journey.include(UUID(), ifContains: [UUID()])
        #expect(journey.tripIDs.count == 3)
    }

    @Test func ontbrekendeVeldenZijnLeesbaar() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001"}"#
        let journey = try JSONDecoder().decode(Journey.self, from: Data(json.utf8))
        #expect(journey.tripIDs.isEmpty && journey.name.isEmpty)
        #expect(journey.addedCosts.isEmpty && journey.excludedCosts.isEmpty)
    }

    @Test func terugzettenVoegtSamenOpIdEnVolgtSamengevoegdeRitten() {
        var merged = trip(0)
        merged.endedAt = t + 86_400
        let old = trip(0.5)
        let kept = Journey(name: "Hier", tripIDs: [merged.id])
        var same = kept
        same.name = "Uit back-up"
        let new = Journey(name: "Nieuw", tripIDs: [old.id])
        let backup = Backup(createdAt: t, trips: [old], refuels: [], car: nil, routes: [:], photo: nil, journeys: [same, new])
        let restore = backup.restore(into: [merged], refuels: [], car: Car(), journeys: [kept], existingRoutes: [])
        #expect(restore.journeys.map(\.name) == ["Hier", "Nieuw"])
        #expect(restore.journeys.last?.tripIDs == [old.id, merged.id])
        #expect(restore.newJourneys == 1)
    }

    @Test func backupMetEnZonderReizen() throws {
        let backup = Backup(createdAt: t, trips: [], refuels: [], car: nil, routes: [:], photo: nil,
                            journeys: [Journey(name: "Wintersport")])
        #expect(try Backup.decode(backup.encoded()) == backup)
        let old = #"{"version":1,"createdAt":0,"trips":[],"refuels":[],"routes":{}}"#
        #expect(try Backup.decode(Data(old.utf8)).journeys == nil)
    }
}

@Suite struct Filteren {
    private func apply(_ filter: TripFilter, _ trips: [Trip], places: [KnownPlace] = []) -> [UUID] {
        filter.apply(to: trips, places: places, now: t, calendar: utc).map(\.id)
    }

    @Test func zoektZonderHoofdlettersEnAccenten() {
        var first = trip(0)
        first.end = Place(latitude: 0, longitude: 0, address: "Rue de l'Église 2, Liège")
        var second = trip(1)
        second.note = "Klant Café Zuid"
        var third = trip(2)
        third.start = Place(latitude: 52, longitude: 5)
        let work = KnownPlace(name: "Werk", latitude: 52, longitude: 5)
        let all = [first, second, third]
        var filter = TripFilter(now: t)
        #expect(!filter.isActive && apply(filter, all).count == 3)
        filter.query = "LIEGE eglise"
        #expect(filter.isActive && apply(filter, all) == [first.id])
        filter.query = "cafe"
        #expect(apply(filter, all) == [second.id])
        filter.query = "wérk"
        #expect(apply(filter, all, places: [work]) == [third.id])
        filter.query = "   "
        #expect(!filter.isActive)
    }

    @Test func soortEnPeriode() {
        let now = trip(0, purpose: .business), lastYear = trip(-365), older = trip(-900)
        let all = [now, lastYear, older]
        var filter = TripFilter(now: t)
        filter.purpose = .business
        #expect(apply(filter, all) == [now.id])
        filter.purpose = nil
        filter.period = .lastYear
        #expect(apply(filter, all) == [lastYear.id])
        filter.period = .custom
        // Andersom ingevuld, en de laatste dag telt helemaal mee.
        filter.from = now.startedAt
        filter.to = lastYear.startedAt
        #expect(apply(filter, all) == [now.id, lastYear.id])
        filter.period = .all
        #expect(apply(filter, all) == [now.id, lastYear.id, older.id])
    }
}

/// Hoogtes worden niet meer getoond, maar wel opgenomen en bewaard.
@Suite struct Hoogte {
    private func route(_ altitudes: [Double?]) -> Route {
        Route(points: altitudes.enumerated().map { index, altitude in
            RoutePoint(time: t + Double(index), latitude: 47 + Double(index) * 0.001, longitude: 11, speed: nil,
                       startsSegment: index == 0, altitude: altitude)
        })
    }

    @Test func routebestandBewaartHoogteEnLeestOudeRegels() {
        let points = route([512.4, nil]).points
        let text = Route.text(for: points)
        #expect(text.split(separator: "\n").map { $0.split(separator: ",", omittingEmptySubsequences: false).count } == [6, 5])
        #expect(Route(text: text).points.map(\.altitude) == [512, nil])
        #expect(Route(text: "\n1780000000.0,52.00000,5.00000,30.0,1").points.first?.altitude == nil)
        #expect(Route.merged(text, "").contains(",512"))
    }

    @Test func opnameNeemtDeHoogteMee() {
        var active = ActiveTrip(trip: Trip(startedAt: t), plan: TripPlan())
        _ = active.receive([GeoSample(time: t, latitude: 47, longitude: 11, accuracy: 5, speed: 20, altitude: 600)], now: t)
        #expect(active.takeRoute().first?.altitude == 600)
    }
}
