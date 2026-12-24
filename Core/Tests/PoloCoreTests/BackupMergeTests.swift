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

    @Test func alleenEenKentekenIngevuldVultDeRestAan() {
        var saved = Car()
        saved.plate = "polo26"
        saved.name = "Uit kopie"
        saved.tankLiters = 45
        saved.serviceKm = 60_000
        saved.isCompanyCar = true
        saved.odometerReading = 48_000
        saved.odometerReadAt = t
        saved.factoryConsumption = 5.4
        saved.factoryPlate = "POLO26"
        var copy = backup(trips: [])
        copy.car = saved
        var mine = Car()
        mine.plate = "PO-LO-26"
        let result = copy.restore(into: [], refuels: [], car: mine, existingRoutes: [])
        var expected = saved
        expected.plate = "PO-LO-26"
        #expect(result.car == expected)
        #expect(result.car.factory != nil)
    }

    @Test func backupVanEenAndereAutoVultDezeNietAan() {
        var saved = Car(), mine = Car()
        saved.plate = "OU-DE-01"
        saved.tankLiters = 45
        saved.odometerReading = 48_000
        saved.odometerReadAt = t
        mine.plate = "PO-LO-26"
        var copy = backup(trips: [])
        copy.car = saved
        #expect(copy.restore(into: [], refuels: [], car: mine, existingRoutes: []).car == mine)
        // Zonder eigen kenteken is het wel jouw auto.
        #expect(copy.restore(into: [], refuels: [], car: Car(), existingRoutes: []).car == saved)
    }

    @Test func nieuwsteMetingWintAlsGroep() {
        var mine = Car(), saved = Car()
        mine.odometerReading = 50_000
        mine.odometerReadAt = t + 100
        mine.portalFuelPercent = 20
        mine.portalFuelReadAt = t
        saved.odometerReading = 48_000
        saved.odometerReadAt = t
        saved.portalFuelPercent = 80
        saved.portalRangeKm = 500
        saved.portalFuelReadAt = t + 100
        var copy = backup(trips: [])
        copy.car = saved
        let result = copy.restore(into: [], refuels: [], car: mine, existingRoutes: []).car
        #expect(result.odometerReading == 50_000 && result.odometerReadAt == t + 100)
        #expect(result.portalFuelPercent == 80 && result.portalRangeKm == 500 && result.portalFuelReadAt == t + 100)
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
