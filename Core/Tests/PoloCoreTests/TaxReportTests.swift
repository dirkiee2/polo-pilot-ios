import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)
private let zone = TimeZone(identifier: "UTC")!
private let vehicle = TaxReport.Vehicle(brand: "Voorbeeld", model: "Model", plate: "PO-LO-26", availableFrom: t - 100 * 86_400)

private func business(_ days: Double, from: Int?, to: Int?) -> Trip {
    var trip = Trip(purpose: .business, startedAt: t + days * 86_400, startOdometer: from)
    trip.endedAt = trip.startedAt + 3600
    trip.endOdometer = to
    trip.start = Place(latitude: 0, longitude: 0, address: "Voorbeeldstraat 1, Utrecht")
    trip.end = Place(latitude: 0, longitude: 0, address: "Kantoorweg 10, Amersfoort")
    return trip
}

@Suite struct Belastingrapport {
    private let interval = DateInterval(start: t - 86_400, end: t + 30 * 86_400)

    @Test func totalenHalenDeOmrijkilometersAfVanZakelijk() {
        var first = business(0, from: 1000, to: 1050)
        first.privateDetourKm = 8
        first.deviatingRoute = "Via Zeist"
        var private1 = Trip(startedAt: t + 86_400, startOdometer: 1050)
        private1.endedAt = private1.startedAt + 600
        private1.endOdometer = 1060
        let outside = business(60, from: 2000, to: 2100)
        let report = TaxReport(trips: [outside, private1, first], vehicle: vehicle, interval: interval)
        #expect(report.trips.map(\.id) == [first.id, private1.id])
        #expect(report.businessKm == 42)
        #expect(report.personalKm == 18)
        #expect(report.detourKm == 8)
        #expect(report.totalKm == 60)
        #expect(report.incompleteTrips.isEmpty)
        #expect(report.missingVehicle.isEmpty)
        #expect(report.issues.isEmpty)
    }

    @Test func meldtWatOntbreektEnNietAansluit() {
        var first = business(0, from: 1000, to: 1050)
        first.end = nil
        let second = business(1, from: 1100, to: nil)
        let report = TaxReport(trips: [first, second], vehicle: TaxReport.Vehicle(brand: "", model: "", plate: ""), interval: interval)
        #expect(TaxReport.missingFields(first) == ["aankomstadres"])
        #expect(TaxReport.missingFields(second) == ["eindstand"])
        #expect(report.missingVehicle.count == 4)
        #expect(report.issues.map(\.kind) == [.gap(km: 50)])
        #expect(report.tripsWithoutOdometer == 1)
    }

    @Test func csvHeeftVoertuigEnBeschermtTegenFormules() {
        var trip = business(0, from: 1000, to: 1050)
        trip.note = "=1+1"
        let csv = TaxReport(trips: [trip], vehicle: vehicle, interval: interval).csv(timeZone: zone)
        #expect(csv.contains("Kenteken;PO-LO-26"))
        #expect(csv.contains("'=1+1"))
        #expect(csv.contains("Privé omgereden km"))
        #expect(csv.contains("kilometerteller"))
        #expect(TaxReport.cells(trip, timeZone: zone).count == TaxReport.header.count)
    }

    @Test func nieuweVeldenBlijvenBewaardEnOudeBestandenLeesbaar() throws {
        var trip = business(0, from: 1000, to: 1050)
        trip.deviatingRoute = "Via Zeist"
        trip.privateDetourKm = 3.5
        #expect(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(trip)) == trip)
        var car = Car()
        car.brand = "Voorbeeld"
        car.kmRate = 0.25
        car.availableFrom = t
        #expect(try JSONDecoder().decode(Car.self, from: JSONEncoder().encode(car)) == car)
        #expect(try JSONDecoder().decode(Car.self, from: Data("{}".utf8)).kmRate == nil)
    }

    @Test func samenvoegenEnSplitsenHoudenDeOmrijgegevens() throws {
        var first = business(0, from: 1000, to: 1050), second = business(0.1, from: 1050, to: 1080)
        first.privateDetourKm = 2
        second.privateDetourKm = 3
        second.deviatingRoute = "Via Zeist"
        let merged = try #require(TripEditing.merge(first, second))
        #expect(merged.privateDetourKm == 5 && merged.deviatingRoute == "Via Zeist")
        var whole = business(0, from: nil, to: nil)
        whole.gpsMeters = 40_000
        whole.privateDetourKm = 4
        let parts = try #require(TripEditing.split(whole, at: whole.startedAt + 1800, route: Route(points: [])))
        #expect(parts.first.privateDetourKm == 4 && parts.second.privateDetourKm == nil)
    }
}

@Suite struct GeschatteStanden {
    private func ride(_ days: Double, km: Double, start: Int? = nil, end: Int? = nil) -> Trip {
        var trip = business(days, from: start, to: end)
        trip.gpsMeters = km * 1000
        return trip
    }

    @Test func lopenVerderVanafDeLaatsteEchteStand() {
        let before = ride(0, km: 10), real = ride(1, km: 50, start: 1000, end: 1050), one = ride(2, km: 20.4)
        let two = ride(3, km: 30.4), measured = ride(5, km: 10)
        let refuel = Refuel(date: t + 4 * 86_400, liters: 20, odometer: 1200)
        let estimates = TaxReport.estimatedOdometers(trips: [before, real, one, two, measured], refuels: [refuel])
        // Voor de eerste echte stand blijft het onbekend.
        #expect(estimates[before.id] == nil && estimates[real.id] == nil)
        #expect(estimates[one.id] == TaxReport.Stands(start: 1050, end: 1070))
        #expect(estimates[two.id] == TaxReport.Stands(start: 1070, end: 1101))
        #expect(estimates[measured.id] == TaxReport.Stands(start: 1200, end: 1210))
        #expect(TaxReport.estimatedOdometers(trips: [one, two]).isEmpty)
    }

    @Test func staanMetPlusMinInHetRapport() {
        let real = ride(0, km: 50, start: 1000, end: 1050), loose = ride(1, km: 20)
        let report = TaxReport(trips: [real, loose], vehicle: vehicle, interval: DateInterval(start: t - 86_400, end: t + 30 * 86_400))
        #expect(TaxReport.cells(loose, stands: report.estimates[loose.id], timeZone: zone)[2...3] == ["±1050", "±1070"])
        #expect(report.csv(timeZone: zone).contains("±1050;±1070"))
        #expect(TaxReport.missingFields(loose) == ["beginstand", "eindstand"])
    }
}
