import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)

private func trip(_ hour: Double, _ start: Int?, _ end: Int?, km: Double = 0) -> Trip {
    var trip = Trip(startedAt: t + hour * 3600, startOdometer: start)
    trip.endedAt = t + hour * 3600 + 1800
    trip.endOdometer = end
    trip.gpsMeters = km * 1000
    return trip
}

@Suite struct Kilometerstandcontrole {
    @Test func sluitendGeeftNiets() {
        #expect(OdometerCheck.issues(trips: []).isEmpty)
        #expect(OdometerCheck.issues(trips: [trip(0, 100, 150), trip(1, 151, 160)]).isEmpty)
    }

    @Test func gatEnAanvulling() throws {
        let a = trip(0, 100, 150), b = trip(5, 180, 200)
        let issue = try #require(OdometerCheck.issues(trips: [b, a]).first)
        #expect(issue.kind == .gap(km: 30))
        #expect(issue.fromTripID == a.id && issue.toTripID == b.id)
        #expect(issue.fromOdometer == 150 && issue.toOdometer == 180)
        let filled = try #require(OdometerCheck.fill(issue))
        #expect(filled.startOdometer == 150 && filled.endOdometer == 180)
        #expect(filled.startedAt == a.endedAt && filled.endedAt == min(b.startedAt, filled.startedAt + Double(filled.odometerKm ?? 0) * 60))
        #expect(filled.purpose == .personal && filled.gpsMeters == 0)
        #expect(filled.note == "Aangevuld uit kilometerstanden")
        #expect(OdometerCheck.issues(trips: [a, filled, b]).isEmpty)
    }

    @Test func ritZonderStandenTeltViaGPS() throws {
        let a = trip(0, 100, 150), loose = trip(1, nil, nil, km: 100)
        #expect(OdometerCheck.issues(trips: [a, loose, trip(2, 252, 260)]).isEmpty)
        let b = trip(2, 280, 290)
        let issue = try #require(OdometerCheck.issues(trips: [a, loose, b]).first)
        #expect(issue.kind == .gap(km: 30))
        let filled = try #require(OdometerCheck.fill(issue))
        #expect(filled.odometerKm == 30)
        #expect(filled.startedAt == loose.endedAt)
        #expect(OdometerCheck.issues(trips: [a, loose, filled, b]).isEmpty)
    }

    @Test func overlapEnTeruglopendNieuwsteEerst() {
        let a = trip(0, 100, 150), b = trip(1, 149, 170), c = trip(2, 170, 160)
        let issues = OdometerCheck.issues(trips: [a, b, c])
        #expect(issues.map(\.kind) == [.decreasing, .overlap(km: 1)])
        #expect(issues.allSatisfy { OdometerCheck.fill($0) == nil })
        #expect(Set(issues.map(\.id)).count == 2)
    }
}

@Suite struct SluitcontroleMetAndereStanden {
    private func meter(_ hour: Double, _ km: Int) -> Refuel { Refuel(date: t + hour * 3600, liters: 20, odometer: km) }

    @Test func gatTussenTankbeurtenMetAlleenRittenZonderStand() throws {
        let trips = [trip(0, nil, nil, km: 50), trip(3, nil, nil, km: 50)]
        let refuels = [meter(1, 1000), meter(5, 1100)]
        let issue = try #require(OdometerCheck.issues(trips: trips, refuels: refuels).first)
        #expect(issue.kind == .gap(km: 50))
        let filled = try #require(OdometerCheck.fill(issue))
        #expect(filled.startOdometer == 1050 && filled.endOdometer == 1100)
        #expect(OdometerCheck.issues(trips: trips + [filled], refuels: refuels).isEmpty)
    }

    @Test func gatNaEindstandTotMeting() throws {
        let trips = [trip(0, 100, 150), trip(1, nil, nil, km: 20)]
        var car = Car()
        (car.odometerReading, car.odometerReadAt) = (200, t + 10 * 3600)
        let issue = try #require(OdometerCheck.issues(trips: trips, car: car).first)
        #expect(issue.kind == .gap(km: 30))
        let filled = try #require(OdometerCheck.fill(issue))
        #expect(OdometerCheck.issues(trips: trips + [filled], car: car).isEmpty)
        // Een stand van tijdens de lopende rit hoort niet bij de bewaarde ritten.
        #expect(OdometerCheck.issues(trips: trips, car: car, activeSince: t + 9 * 3600).isEmpty)
    }

    @Test func ritMetAlleenEenEindstand() throws {
        let trips = [trip(0, 100, 150), trip(2, nil, 220, km: 40)]
        let issue = try #require(OdometerCheck.issues(trips: trips).first)
        #expect(issue.kind == .gap(km: 30))
        let filled = try #require(OdometerCheck.fill(issue))
        #expect(filled.startOdometer == 150 && filled.endOdometer == 180)
        #expect(OdometerCheck.issues(trips: trips + [filled]).isEmpty)
    }

    @Test func standDieKloptOfNietKanIsGeenProbleem() {
        let trips = [trip(0, 100, 150), trip(5, 150, 170)]
        // Passend, lager dan de vorige, hoger dan de volgende rit, van voor de eerste rit en van tijdens een rit.
        for refuel in [meter(2, 150), meter(2, 90), meter(2, 9000), meter(-5, 10), meter(5.2, 165)] {
            #expect(OdometerCheck.issues(trips: trips, refuels: [refuel]).isEmpty)
        }
        #expect(OdometerCheck.issues(trips: [], refuels: [meter(0, 10), meter(1, 900)]).isEmpty)
    }
}
