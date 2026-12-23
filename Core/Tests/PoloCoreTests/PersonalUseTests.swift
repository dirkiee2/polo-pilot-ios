import Foundation
import Testing
@testable import PoloCore

@Suite struct LeaseAuto {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func trip(_ km: Double, _ start: Date, _ purpose: TripPurpose = .personal, detour: Double? = nil, review: Bool = false) -> Trip {
        var trip = Trip(purpose: purpose, startedAt: start)
        trip.gpsMeters = km * 1000
        trip.privateDetourKm = detour
        trip.needsReview = review
        return trip
    }

    @Test(arguments: [(399.0, DueStatus.good), (400, .soon), (500, .soon), (500.4, .late), (501, .late)])
    func grenzen(km: Double, status: DueStatus) {
        let use = PersonalUse(trips: [trip(km, date(2030, 3, 1))], year: 2030, calendar: calendar)
        #expect(use.status == status)
    }

    /// De eerste twee zijn de voorbeelden van de Belastingdienst.
    @Test func deelVanHetJaarGeeftEenLagereGrens() {
        func limit(_ from: Date?, _ until: Date?) -> Double {
            var car = Car()
            (car.availableFrom, car.availableUntil) = (from, until)
            return PersonalUse(trips: [], year: 2030, car: car, calendar: calendar).limitKm
        }
        #expect(limit(date(2030, 1, 1), date(2030, 3, 31)) == 125)
        #expect(limit(date(2030, 1, 1), date(2030, 5, 31)) == 208)
        #expect(limit(date(2030, 7, 1), nil) == 250)
        #expect(limit(date(2030, 6, 16), nil) == 270)
        #expect(limit(date(2029, 5, 1), nil) == 500)
        #expect(limit(nil, nil) == 500)
        #expect(limit(date(2031, 1, 1), nil) == 500)

        var car = Car()
        car.availableFrom = date(2030, 7, 1)
        func status(_ km: Double) -> DueStatus {
            PersonalUse(trips: [trip(km, date(2030, 8, 1))], year: 2030, car: car, calendar: calendar).status
        }
        #expect(status(199) == .good && status(200) == .soon && status(250) == .soon && status(251) == .late)
    }

    @Test func rekenruisMaaktVanPrecies500NietMeer() {
        let trips = (0..<5000).map { _ in trip(0.1, date(2030, 3, 1)) }
        let use = PersonalUse(trips: trips, year: 2030, calendar: calendar)
        #expect(use.wholeKm == 500)
        #expect(use.status == .soon)
    }

    @Test func ritTeltInHetJaarWaarinHijBegon() {
        var night = trip(100, date(2030, 12, 31, 23))
        night.endedAt = date(2031, 1, 1, 1)
        let trips = [night, trip(30, date(2031, 1, 1, 0))]
        #expect(PersonalUse(trips: trips, year: 2030, calendar: calendar).km == 100)
        #expect(PersonalUse(trips: trips, year: 2031, calendar: calendar).km == 30)
    }

    @Test func privéOmgeredenTeltMeeEnDeLopendeRitOok() {
        let trips = [trip(80, date(2030, 3, 1), .business, detour: 12),
                     trip(20, date(2030, 3, 2), .business, review: true),
                     trip(40, date(2030, 3, 3), review: true)]
        let finished = PersonalUse(trips: trips, year: 2030, calendar: calendar)
        #expect(finished.km == 52)
        #expect(finished.needsReview == 2)
        let driving = PersonalUse(trips: trips, active: trip(8, date(2030, 3, 4), review: true), year: 2030, calendar: calendar)
        #expect(driving.km == 60)
        #expect(driving.needsReview == 2)
        #expect(PersonalUse(trips: trips, active: trip(8, date(2029, 3, 4)), year: 2030, calendar: calendar).km == 52)
    }

    @Test func alleenEenHeelKalenderjaarHeeftEenGrens() {
        let year = DateInterval(start: date(2030, 1, 1, 0), end: date(2031, 1, 1, 0))
        #expect(PersonalUse.wholeYear(year, calendar: calendar) == 2030)
        #expect(PersonalUse.wholeYear(DateInterval(start: year.start, end: date(2030, 12, 31, 0)), calendar: calendar) == nil)
        #expect(PersonalUse.wholeYear(DateInterval(start: date(2030, 2, 1, 0), end: year.end), calendar: calendar) == nil)
    }

    @Test func oudeAutoIsEenEigenAuto() throws {
        let old = try JSONDecoder().decode(Car.self, from: Data(#"{"name":"Mijn Polo","tankLiters":40,"hasRecall":false}"#.utf8))
        #expect(!old.isCompanyCar && !old.tracksPersonalLimit && !old.hasFuelCard)
        var car = old
        car.tracksPersonalLimit = true
        car.hasFuelCard = true
        // Zonder auto van de zaak doet de bewaking niets.
        #expect(!car.watchesPersonalLimit)
        car.isCompanyCar = true
        #expect(car.watchesPersonalLimit)
        #expect(try JSONDecoder().decode(Car.self, from: JSONEncoder().encode(car)) == car)
    }

}
