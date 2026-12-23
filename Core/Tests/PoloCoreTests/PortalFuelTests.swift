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

    @Test func verouderdVanafEenHalfUur() {
        let now = Date()
        #expect(!CarData.Reading(1, at: now.addingTimeInterval(-29 * 60)).isStale(at: now))
        #expect(CarData.Reading(1, at: now.addingTimeInterval(-30 * 60)).isStale(at: now))
        #expect(!CarData.Reading(1, at: nil).isStale(at: now))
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
        let fuel = try #require(CarEstimate.portalFuel(car: car(), trips: [trip(100), trip(50, hoursAgo: 5)], refuels: refuels, now: now))
        #expect(fuel.rangeKm == 300)
        #expect(abs(fuel.liters - 14) < 0.001)
        #expect(fuel.drivenKm == 100)
        #expect(!fuel.isFactory)
    }

    @Test func zonderVerbruikNaarVerhouding() throws {
        let fuel = try #require(CarEstimate.portalFuel(car: car(), trips: [trip(100)], refuels: [], now: now))
        #expect(fuel.rangeKm == 300)
        #expect(abs(fuel.liters - 15) < 0.001)
        let empty = try #require(CarEstimate.portalFuel(car: car(), trips: [trip(900)], refuels: [], now: now))
        #expect(empty.rangeKm == 0 && empty.liters == 0)
    }

    @Test func eenWaardeAlleenMetVerbruik() throws {
        #expect(CarEstimate.portalFuel(car: car(range: nil), trips: [], refuels: [], now: now) == nil)
        #expect(CarEstimate.portalFuel(car: car(percent: nil), trips: [], refuels: [], now: now) == nil)
        let percent = try #require(CarEstimate.portalFuel(car: car(range: nil), trips: [], refuels: refuels, now: now))
        #expect(abs(percent.rangeKm - 20 / 6 * 100) < 0.001)
        let range = try #require(CarEstimate.portalFuel(car: car(percent: nil), trips: [], refuels: refuels, now: now))
        #expect(abs(range.liters - 24) < 0.001)
    }

    @Test func latereTankbeurtLaatDeMetingVervallen() {
        let later = refuels + [Refuel(date: now.addingTimeInterval(-60), liters: 10, isFull: false)]
        #expect(CarEstimate.portalFuel(car: car(), trips: [], refuels: later, now: now) == nil)
        #expect(CarEstimate.current(car: car(), trips: [], refuels: later, now: now)?.measuredAt == nil)
    }

    @Test func alleenNieuwerDanDeLaatsteVolleTank() {
        #expect(CarEstimate.current(car: car(), trips: [], refuels: refuels, now: now)?.rangeKm == 400)
        var old = car()
        old.portalFuelReadAt = now.addingTimeInterval(-15 * 86_400)
        #expect(CarEstimate.current(car: old, trips: [], refuels: refuels, now: now)?.measuredAt == nil)
    }

    @Test func herkomstInTekst() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        var fuel = try #require(CarEstimate.portalFuel(car: car(), trips: [trip(12)], refuels: [], now: now))
        fuel.measuredAt = ISO8601DateFormatter().date(from: "2026-12-23T14:10:00Z")
        #expect(fuel.sourceText(timeZone: zone) == "Volkswagen, gemeten 23 dec om 14:10\nmin 12 km gereden, schatting")
    }

    @Test func oudeAutoBlijftLeesbaarEnNieuweVeldenKomenTerug() throws {
        #expect(try JSONDecoder().decode(Car.self, from: Data("{}".utf8)).portalFuelReadAt == nil)
        #expect(try JSONDecoder().decode(Car.self, from: JSONEncoder().encode(car())) == car())
    }
}
