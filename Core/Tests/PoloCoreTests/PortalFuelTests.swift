import Foundation
import Testing
@testable import PoloCore

@Suite struct PortaalImportTests {
    private func entry(_ name: String, _ value: String, _ time: String = "2026-11-07T10:00:00Z") -> String {
        "{\"dataFieldName\":\"\(name)\",\"value\":\"\(value)\",\"timestampUtc\":\"\(time)\"}"
    }

    private func file(_ entries: [String], vin: String = "DEMO0000000000001") -> Data {
        Data("{\"vin\":\"\(vin)\",\"Data\":[\(entries.joined(separator: ","))]}".utf8)
    }

    @Test func actieradiusKiestDeGecombineerde() {
        let both = PortalData.read([file([entry("cruising_range_primary_engine", "400"), entry("cruising_range_combined", "420")])])
        #expect(both.values.rangeKm?.value == 420)
        let primary = PortalData.read([file([entry("cruising_range_primary_engine", "400"), entry("cruising_range_combined", "4294967295")])])
        #expect(primary.values.rangeKm?.value == 400)
        #expect(PortalData.read([file([entry("cruising_range_combined", "2001")])]).values.rangeKm == nil)
        let later = PortalData.read([file([entry("cruising_range_combined", "420", "2026-11-01T10:00:00Z"),
                                           entry("cruising_range_primary_engine", "90", "2026-11-05T10:00:00Z")])])
        #expect(later.values.rangeKm?.value == 90)
        #expect(PortalData.read([file([entry("cruising_range_combined", "0"), entry("cruising_range_primary_engine", "400")])]).values.rangeKm?.value == 400)
        let miles = PortalData.read([file([entry("cruising_range_combined", "300"), entry("mileage.unit", "mi")])])
        #expect(miles.values.rangeKm == nil)
    }

    @Test func nieuwsteWintEnLegeEnKapotteBestandenWordenGeteld() {
        let old = file([entry("fuel_level_current_level", "80", "2026-11-01T10:00:00Z"), entry("cruising_range_combined", "500")])
        let new = file([entry("fuel_level_current_level", "22", "2026-11-05T10:00:00Z")])
        let summary = PortalData.read(archives: [[new], [file([])], [old], [Data("kapot".utf8)], [file([])]])
        #expect(summary.values.fuelPercent?.value == 22)
        #expect(summary.values.rangeKm?.value == 500)
        #expect(summary.empty == 2)
        #expect(summary.unreadable == 1)
        #expect(!summary.differentCars)
        #expect(PortalData.read(archives: [[file([])]]).values.isEmpty)
        #expect(PortalData.notices(total: 5, empty: 3, unreadable: 0, tooLarge: 0) == ["In 3 van de 5 bestanden zaten geen gegevens."])
        #expect(PortalData.notices(total: 2, empty: 2, unreadable: 0, tooLarge: 0).first?.contains("stilstond") == true)
        #expect(PortalData.notices(total: 3, empty: 0, unreadable: 1, tooLarge: 0) == ["1 van de 3 bestanden was niet te lezen."])
    }

    @Test func verschillendeAutosGevenNiets() {
        let other = file([entry("mileage", "5000")], vin: "DEMO0000000000002")
        let summary = PortalData.read(archives: [[file([entry("mileage", "12000")])], [other]])
        #expect(summary.differentCars)
        #expect(summary.values.isEmpty)
        #expect(summary.fieldNames.isEmpty)
    }

    @Test func metingVoorOvernemen() {
        let now = Date()
        var data = CarData(fuelPercent: .init(60, at: now), rangeKm: .init(450, at: now.addingTimeInterval(-60)))
        #expect(data.fuelMeasurement == .init(percent: 60, rangeKm: 450, readAt: now.addingTimeInterval(-60)))
        data.rangeKm = .init(450, at: now.addingTimeInterval(-86_400))
        #expect(data.fuelMeasurement == .init(percent: 60, rangeKm: nil, readAt: now))
        #expect(CarData(fuelPercent: .init(60, at: nil)).fuelMeasurement == nil)
    }
}

@Suite struct PortaalSchattingTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func car(percent: Int? = 50, range: Int? = 400) -> Car {
        var car = Car()
        car.tankLiters = 40
        car.portalFuelPercent = percent
        car.portalRangeKm = range
        car.portalFuelReadAt = now.addingTimeInterval(-3600)
        return car
    }

    private func trip(_ km: Double, hoursAgo: Double = 0.5) -> Trip {
        var trip = Trip(startedAt: now.addingTimeInterval(-hoursAgo * 3600))
        trip.endedAt = trip.startedAt.addingTimeInterval(600)
        trip.gpsMeters = km * 1000
        return trip
    }

    /// Twee volle tanken van lang geleden: eigen verbruik 6,0.
    private var refuels: [Refuel] {
        [Refuel(date: now.addingTimeInterval(-20 * 86_400), liters: 30, odometer: 10_000),
         Refuel(date: now.addingTimeInterval(-10 * 86_400), liters: 30, odometer: 10_500)]
    }

    @Test func gemetenMinGereden() throws {
        let fuel = try #require(CarEstimate.current(car: car(), trips: [trip(100), trip(50, hoursAgo: 5)], refuels: refuels, now: now))
        #expect(fuel.rangeKm == 300)
        #expect(abs((fuel.liters ?? -1) - 14) < 0.001)
        #expect(fuel.drivenKm == 100)
        #expect(!fuel.isFactory)
    }

    @Test func zonderVerbruikNaarVerhouding() throws {
        let fuel = try #require(CarEstimate.current(car: car(), trips: [trip(100)], refuels: [], now: now))
        #expect(fuel.rangeKm == 300)
        #expect(abs((fuel.liters ?? -1) - 15) < 0.001)
        let empty = try #require(CarEstimate.current(car: car(), trips: [trip(900)], refuels: [], now: now))
        #expect(empty.rangeKm == 0 && empty.liters == 0)
    }

    @Test func eenPercentageAlleenMetVerbruik() throws {
        #expect(CarEstimate.current(car: car(range: nil), trips: [], refuels: [], now: now) == nil)
        let percent = try #require(CarEstimate.current(car: car(range: nil), trips: [], refuels: refuels, now: now))
        #expect(abs(percent.rangeKm - 20 / 6 * 100) < 0.001)
        let range = try #require(CarEstimate.current(car: car(percent: nil), trips: [], refuels: refuels, now: now))
        #expect(abs((range.liters ?? -1) - 24) < 0.001)
    }

    @Test func bereikVanHetDashboardGeldtOokZonderVerbruik() throws {
        var own = car(percent: nil)
        own.fuelFromDashboard = true
        let fuel = try #require(CarEstimate.current(car: own, trips: [trip(100)], refuels: [], now: now))
        #expect(fuel.rangeKm == 300 && fuel.source == .dashboard && fuel.drivenKm == 100)
        #expect(fuel.liters == nil && fuel.level == nil)
        // Zonder verbruik is niet te zeggen hoeveel kilometer een tankbeurt toevoegt.
        let later = [Refuel(date: now.addingTimeInterval(-60), liters: 10, isFull: false)]
        #expect(CarEstimate.current(car: own, trips: [], refuels: later, now: now) == nil)
        #expect(CarEstimate.litersToFill(fuel: fuel, tankLiters: 40) == 30)
    }

    @Test func latereHalveTankbeurtTeltBijDeMeting() throws {
        let later = refuels + [Refuel(date: now.addingTimeInterval(-60), liters: 10, isFull: false)]
        let fuel = try #require(CarEstimate.current(car: car(), trips: [], refuels: later, now: now))
        #expect(abs((fuel.liters ?? -1) - 30) < 0.001)
        #expect(abs(fuel.rangeKm - (400 + 10.0 / 6 * 100)) < 0.001)
        #expect(fuel.source == .volkswagen)
        // Nooit meer dan er op dat moment in de tank past.
        let much = refuels + [Refuel(date: now.addingTimeInterval(-60), liters: 35, isFull: false)]
        #expect(CarEstimate.current(car: car(), trips: [], refuels: much, now: now)?.liters == 40)
    }

    @Test func gemisteTankbeurtNaHetIJkpuntIsOnbekend() {
        let missed = refuels + [Refuel(date: now.addingTimeInterval(-60), liters: 10, isFull: false, missedPrevious: true)]
        #expect(CarEstimate.current(car: car(), trips: [], refuels: missed, now: now) == nil)
        var newer = car()
        newer.portalFuelReadAt = now
        #expect(CarEstimate.current(car: newer, trips: [], refuels: missed, now: now)?.rangeKm == 400)
    }

    @Test func alleenNieuwerDanDeLaatsteVolleTank() {
        #expect(CarEstimate.current(car: car(), trips: [], refuels: refuels, now: now)?.rangeKm == 400)
        var old = car()
        old.portalFuelReadAt = now.addingTimeInterval(-15 * 86_400)
        #expect(CarEstimate.current(car: old, trips: [], refuels: refuels, now: now)?.source == .fullTank)
    }

    @Test func herkomstInTekst() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        var fuel = try #require(CarEstimate.current(car: car(), trips: [trip(12)], refuels: [], now: now))
        fuel.measuredAt = ISO8601DateFormatter().date(from: "2026-12-23T14:10:00Z")
        #expect(fuel.sourceText(timeZone: zone) == "Volkswagen, gemeten 23 dec om 14:10, min 12 km gereden, schatting")
        fuel.source = .dashboard
        fuel.drivenKm = 0
        #expect(fuel.sourceText(timeZone: zone) == "Dashboard, gemeten 23 dec om 14:10")
        fuel.source = .fullTank
        #expect(fuel.sourceText(timeZone: zone) == "Sinds je volle tank op 23 dec")
    }

    /// Een week: volle tank zonder stand, meting, halve tank en weer vol. Het bereik valt nooit weg.
    @Test func eenWeekLangBlijftHetBereikBekend() throws {
        var car = Car()
        car.plate = "PO-LO-26"
        (car.factoryConsumption, car.factoryPlate) = (5, "POLO26")
        let day = 86_400.0
        var refuels = [Refuel(date: now, liters: 30)]
        var trips: [Trip] = []
        func fuel(_ days: Double) -> CarEstimate.Fuel? {
            CarEstimate.current(car: car, trips: trips, refuels: refuels, now: now.addingTimeInterval(days * day))
        }
        func drive(_ km: Double, day index: Double) {
            var trip = Trip(startedAt: now.addingTimeInterval(index * day))
            trip.endedAt = trip.startedAt.addingTimeInterval(3600)
            trip.gpsMeters = km * 1000
            trips.append(trip)
        }

        #expect(fuel(0)?.rangeKm == 800)
        #expect(fuel(0)?.isFactory == true)
        drive(100, day: 1)
        #expect(fuel(2)?.rangeKm == 700)

        (car.portalFuelPercent, car.portalRangeKm, car.portalFuelReadAt) = (80, 650, now.addingTimeInterval(2 * day))
        #expect(fuel(2)?.rangeKm == 650)
        drive(150, day: 3)
        let driven = try #require(fuel(4))
        #expect(driven.rangeKm == 500 && driven.drivenKm == 150)
        // Gemeten min gereden rust niet op de fabrieksopgave.
        #expect(!driven.isFactory)

        refuels.append(Refuel(date: now.addingTimeInterval(4 * day), liters: 10, isFull: false))
        #expect(fuel(4)?.rangeKm == 700)
        #expect(fuel(4)?.isFactory == true)
        drive(200, day: 5)
        #expect(fuel(6)?.rangeKm == 500)

        refuels.append(Refuel(date: now.addingTimeInterval(6 * day), liters: 20, odometer: 30_000))
        #expect(fuel(6)?.rangeKm == 800)
        #expect(fuel(6)?.source == .fullTank)
        drive(50, day: 6.5)
        #expect(fuel(7)?.rangeKm == 750)
    }

    @Test func volleTankZonderEigenVerbruikRekentNaarDeLaatsteMeting() throws {
        let full = [Refuel(date: now, liters: 25)]
        let fuel = try #require(CarEstimate.current(car: car(), trips: [], refuels: full, now: now))
        #expect(abs(fuel.rangeKm - 800) < 0.001)
        #expect(!fuel.isFactory)
        #expect(CarEstimate.current(car: car(percent: nil, range: nil), trips: [], refuels: full, now: now) == nil)
    }

    @Test func oudeAutoBlijftLeesbaarEnNieuweVeldenKomenTerug() throws {
        #expect(try JSONDecoder().decode(Car.self, from: Data("{}".utf8)).portalFuelReadAt == nil)
        #expect(try JSONDecoder().decode(Car.self, from: JSONEncoder().encode(car())) == car())
    }
}
