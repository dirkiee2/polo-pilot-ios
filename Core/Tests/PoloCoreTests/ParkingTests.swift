import Foundation
import Testing
@testable import PoloCore

private let t0 = Date(timeIntervalSince1970: 1_798_264_800)

@Suite struct Parkeren {
    @Test func ontstaatAlleenBijEenPlek() {
        var trip = Trip(startedAt: t0)
        trip.endedAt = t0 + 600
        #expect(Parking(trip: trip) == nil)
        trip.end = Place(latitude: 0, longitude: 0, address: "Ingetypt")
        #expect(Parking(trip: trip) == nil)
        trip.end = Place(latitude: 52, longitude: 5)
        #expect(Parking(trip: trip)?.parkedAt == t0 + 600)
        #expect(Parking(trip: trip)?.tripID == trip.id)
    }

    @Test func etageEnVak() {
        var parking = Parking(place: Place(latitude: 52, longitude: 5), parkedAt: t0)
        #expect(parking.spotText == nil)
        parking.level = "2"
        parking.spot = "14"
        #expect(parking.spotText == "Etage 2, vak 14")
        parking.level = " "
        #expect(parking.spotText == "Vak 14")
        parking.level = "etage -1"
        parking.spot = nil
        #expect(parking.spotText == "Etage -1")
    }

    @Test func herinneringenAlleenInDeToekomst() {
        var parking = Parking(place: Place(latitude: 52, longitude: 5), parkedAt: t0)
        #expect(parking.reminders(after: t0).isEmpty)
        #expect(parking.timeLeftText(at: t0) == nil)
        parking.expiresAt = t0 + 3600
        #expect(parking.reminders(after: t0).map(\.date) == [t0 + 2700, t0 + 3600])
        #expect(parking.reminders(after: t0 + 3000).map(\.id) == ["parkeren-op-tijd"])
        #expect(parking.timeLeftText(at: t0) == "Nog 1 uur")
        #expect(parking.timeLeftText(at: t0 + 3599) == "Nog 1 min")
        #expect(parking.timeLeftText(at: t0 + 3600) == "Parkeertijd voorbij")
    }

    @Test func bewaartAlles() throws {
        let parking = Parking(place: Place(latitude: 52, longitude: 5), parkedAt: t0, level: "1", note: "bij de lift",
                              photoFile: "parkeren.jpg", expiresAt: t0 + 60, tripID: UUID())
        #expect(try JSONDecoder().decode(Parking.self, from: JSONEncoder().encode(parking)) == parking)
    }
}
