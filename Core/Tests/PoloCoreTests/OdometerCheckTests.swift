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
