import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)

private func trip(_ day: Double, km: Double, note: String = "") -> Trip {
    var trip = Trip(startedAt: t + day * 86_400)
    trip.endedAt = trip.startedAt + 3600
    trip.gpsMeters = km * 1000
    trip.note = note
    return trip
}

private func car(_ name: String) -> Car {
    var car = Car()
    car.name = name
    return car
}

@Suite struct Terugzetten {
    private let trips = [trip(2, km: 30.3), trip(1, km: 20.2), trip(0, km: 10.1)]
    private let refuels = [Refuel(date: t + 86_400, liters: 30, total: 60, odometer: 1500),
                           Refuel(date: t, liters: 35, total: 70, odometer: 1000)]

    private func backup(trips: [Trip], routes: [String: String] = [:]) -> Backup {
        Backup(createdAt: t, trips: trips, refuels: refuels, car: car("Uit kopie"), routes: routes, photo: nil)
    }

    private func totals(_ trips: [Trip], _ refuels: [Refuel]) -> Statistics {
        Statistics(trips: trips, refuels: refuels, interval: nil, step: .month, calendar: Calendar(identifier: .gregorian))
    }

    @Test func opEenLegeAppZijnDeTotalenGelijk() throws {
        let decoded = try Backup.decode(backup(trips: trips.reversed()).encoded())
        let result = decoded.restore(into: [], refuels: [], car: Car(), existingRoutes: [])
        #expect(result.trips == trips && result.refuels == refuels)
        #expect(totals(result.trips, result.refuels) == totals(trips, refuels))
        #expect(result.car == car("Uit kopie"))
        #expect(result.newTrips == 3 && result.newRefuels == 2 && result.alreadyPresent == 0)
    }

    @Test func terugNaarZichzelfVoegtNietsToe() {
        let routes = Dictionary(uniqueKeysWithValues: trips.map { ($0.id.uuidString, "x") })
        let result = backup(trips: trips, routes: routes)
            .restore(into: trips, refuels: refuels, car: car("Van mij"), existingRoutes: Set(trips.map(\.id)))
        #expect(result.trips == trips && result.refuels == refuels && result.car == car("Van mij"))
        #expect(result.routes.isEmpty)
        #expect(result.newTrips == 0 && result.newRefuels == 0 && result.alreadyPresent == 5)
    }

    @Test func toestelWintEnDubbelTeltEenKeer() {
        var changed = trips[0]
        changed.note = "Oud"
        let extra = trip(5, km: 1)
        let result = backup(trips: [changed, changed, extra, extra]).restore(into: trips, refuels: [], car: Car(), existingRoutes: [])
        #expect(result.trips == [extra] + trips)
        #expect(result.newTrips == 1 && result.newRefuels == 2 && result.alreadyPresent == 1)
    }

    @Test func losseRittenUitEenSamengevoegdeRitKomenNietTerug() throws {
        let merged = try #require(TripEditing.merge(trips[1], trips[2]))
        let result = backup(trips: trips).restore(into: [trips[0], merged], refuels: refuels, car: Car(), existingRoutes: [])
        #expect(result.trips == [trips[0], merged])
        #expect(result.newTrips == 0 && result.alreadyPresent == 5)
    }

    @Test func plekkenKomenErbijEnDieOpHetToestelWinnen() {
        let mine = KnownPlace(name: "Van mij", latitude: 52, longitude: 5)
        var old = mine
        old.name = "Oud"
        let extra = KnownPlace(name: "Werk", latitude: 52.1, longitude: 5, kind: .work)
        var copy = backup(trips: [])
        copy.places = [old, extra, extra]
        let result = copy.restore(into: [], refuels: [], car: Car(), places: [mine], existingRoutes: [])
        #expect(result.places == [mine, extra] && result.newPlaces == 1)
    }

    @Test func routesAlleenWaarZeOntbreken() {
        let routes = [trips[0].id.uuidString: "nieuw", trips[1].id.uuidString: "bestaat", UUID().uuidString: "zonder rit", "kapot": "x"]
        let result = backup(trips: [], routes: routes)
            .restore(into: trips, refuels: [], car: Car(), existingRoutes: [trips[1].id])
        #expect(result.routes == [trips[0].id: "nieuw"])
    }
}
