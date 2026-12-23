import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)

/// Verzonnen plekken. 0,001 graad noorderbreedte is ongeveer 111 meter.
private let home = KnownPlace(name: "Thuis", latitude: 52, longitude: 5, kind: .home)
private let work = KnownPlace(name: "Werk", latitude: 52.1, longitude: 5, kind: .work)
private let gym = KnownPlace(name: "Sporthal", latitude: 52.2, longitude: 5)
private let places = [home, work, gym]

private func place(_ latitude: Double, address: String? = nil) -> Place {
    Place(latitude: latitude, longitude: 5, address: address)
}

private func trip(_ day: Double, from: Double, to: Double, purpose: TripPurpose = .personal, review: Bool = false) -> Trip {
    var trip = Trip(purpose: purpose, startedAt: t + day * 86_400)
    trip.endedAt = trip.startedAt + 1800
    trip.start = place(from)
    trip.end = place(to)
    trip.needsReview = review
    return trip
}

@Suite struct VastePlekken {
    @Test func herkentDeDichtstbijzijndeBinnenDeStraal() {
        #expect(PlaceRules.match(place(52.001), in: places) == home)
        #expect(PlaceRules.match(place(52.002), in: places) == nil)
        var wide = KnownPlace(name: "Wijk", latitude: 52.0015, longitude: 5, radius: 500)
        #expect(PlaceRules.match(place(52.0012), in: [home, wide]) == wide)
        wide.radius = 10
        #expect(PlaceRules.match(place(52.0012), in: [home, wide]) == home)
    }

    @Test func zonderPositieIsErGeenPlek() {
        let nowhere = KnownPlace(name: "Nergens", latitude: 0, longitude: 0)
        #expect(PlaceRules.match(Place(latitude: 0, longitude: 0, address: "Ingetypt"), in: [nowhere]) == nil)
        #expect(PlaceRules.match(nil, in: places) == nil)
        #expect(PlaceRules.label(place(52, address: "Voorbeeldstraat 1"), in: places) == "Thuis")
        #expect(PlaceRules.label(place(53, address: "Voorbeeldstraat 1"), in: places) == "Voorbeeldstraat 1")
        #expect(PlaceRules.label(place(53), in: places) == nil)
    }

    @Test func woonWerkIsZakelijkBeideKantenOp() {
        for (from, to) in [(52.0, 52.1), (52.1, 52.0)] {
            #expect(PlaceRules.suggestedPurpose(for: trip(0, from: from, to: to), places: places, history: []) == .business)
        }
        #expect(PlaceRules.suggestedPurpose(for: trip(0, from: 52, to: 52.2), places: places, history: []) == nil)
        #expect(PlaceRules.suggestedPurpose(for: trip(0, from: 52, to: 53), places: places, history: []) == nil)
        #expect(PlaceRules.suggestedPurpose(for: trip(0, from: 52, to: 52), places: places, history: []) == nil)
    }

    @Test func deLaatsteEigenKeuzeGaatVoor() {
        let history = [trip(1, from: 52, to: 52.1, purpose: .business),
                       trip(2, from: 52.1, to: 52, purpose: .personal),
                       // Nog niet nagekeken, dus geen keuze van de gebruiker.
                       trip(3, from: 52, to: 52.1, purpose: .business, review: true),
                       trip(4, from: 52, to: 52.2, purpose: .business)]
        let new = trip(5, from: 52, to: 52.1, review: true)
        #expect(PlaceRules.suggestedPurpose(for: new, places: places, history: history + [new]) == .personal)
        #expect(PlaceRules.suggestedPurpose(for: trip(5, from: 52.2, to: 52), places: places, history: history) == .business)
    }

    @Test func stelVaakBezochteAankomstenVoor() {
        let trips = [trip(0, from: 52, to: 53), trip(1, from: 52, to: 53.001), trip(2, from: 52, to: 53),
                     trip(3, from: 52, to: 54), trip(4, from: 52, to: 54), trip(5, from: 52, to: 54), trip(6, from: 52, to: 54),
                     // Twee keer is te weinig, en thuis heeft al een naam.
                     trip(7, from: 52, to: 55), trip(8, from: 52, to: 55),
                     trip(9, from: 53, to: 52), trip(10, from: 53, to: 52), trip(11, from: 53, to: 52)]
        #expect(PlaceRules.suggestions(trips: trips, known: places).map(\.latitude) == [54, 53])
        #expect(PlaceRules.suggestions(trips: trips, known: []).map(\.latitude) == [54, 52, 53])
        var named = trips
        named[0].end?.address = "Voorbeeldweg 2"
        #expect(PlaceRules.suggestions(trips: named, known: places).last?.address == "Voorbeeldweg 2")
    }

    @Test func ontbrekendeVeldenKrijgenDeStandaardwaarde() throws {
        let text = #"{"id":"00000000-0000-0000-0000-000000000001","latitude":52,"longitude":5}"#
        let decoded = try JSONDecoder().decode(KnownPlace.self, from: Data(text.utf8))
        #expect(decoded.name == "" && decoded.radius == 150 && decoded.kind == .other)
        #expect(try JSONDecoder().decode(KnownPlace.self, from: JSONEncoder().encode(home)) == home)
    }
}
