import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)

private func trip(_ day: Double, from: Place?, to: Place?) -> Trip {
    var trip = Trip(startedAt: t + day * 86_400)
    trip.endedAt = trip.startedAt + 600
    trip.start = from
    trip.end = to
    return trip
}

@Suite struct Adressen {
    @Test func nieuwsteEerstZonderAdresEnMetEchtePlek() {
        let old = trip(0, from: Place(latitude: 52, longitude: 5), to: Place(latitude: 0, longitude: 0))
        let new = trip(2, from: Place(latitude: 52, longitude: 5, address: "Voorbeeldstraat 1"), to: Place(latitude: 52.1, longitude: 5))
        let refuel = Refuel(date: t + 86_400, liters: 30, place: Place(latitude: 51, longitude: 5))
        let missing = AddressRules.missing(trips: [old, new], refuels: [refuel, Refuel(date: t, liters: 1)])
        #expect(missing.map(\.target) == [.tripEnd(new.id), .refuel(refuel.id), .tripStart(old.id)])
        let after = AddressRules.missing(trips: [old, new], refuels: [refuel], failed: [.tripEnd(new.id)])
        #expect(after.map(\.target) == [.refuel(refuel.id), .tripStart(old.id), .tripEnd(new.id)])
    }

    @Test func leeggemaaktAdresWordtNietOpnieuwGevuld() {
        let cleared = trip(0, from: Place(latitude: 52, longitude: 5, address: ""), to: nil)
        #expect(AddressRules.missing(trips: [cleared], refuels: []).isEmpty)
    }

    @Test func hergebruiktDichtstbijzijndeAdresBinnen50Meter() {
        // 0,0001 graad is ongeveer 11 meter.
        let trips = [trip(0, from: Place(latitude: 52.0003, longitude: 5, address: "Verder"),
                          to: Place(latitude: 52.0001, longitude: 5, address: "Dichtbij"))]
        #expect(AddressRules.known(near: Place(latitude: 52, longitude: 5), trips: trips, refuels: []) == "Dichtbij")
        #expect(AddressRules.known(near: Place(latitude: 52.002, longitude: 5), trips: trips, refuels: []) == nil)
        let typed = [trip(0, from: Place(latitude: 0, longitude: 0, address: "Zonder plek"), to: nil)]
        #expect(AddressRules.known(near: Place(latitude: 0, longitude: 0), trips: typed, refuels: []) == nil)
    }

    @Test func wachttijdVerdubbeltTotEenUur() {
        var backoff = AddressBackoff()
        #expect(backoff.allows(t))
        for minutes in [5.0, 10, 20, 40, 60, 60] {
            backoff.failed(at: t)
            #expect(!backoff.allows(t + minutes * 60 - 1))
            #expect(backoff.allows(t + minutes * 60))
        }
        backoff.succeeded()
        backoff.failed(at: t)
        #expect(backoff.allows(t + 300))
    }
}
