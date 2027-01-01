import Foundation
import Testing
@testable import PoloCore

private let t0 = Date(timeIntervalSince1970: 1_798_264_800)
private let hour: TimeInterval = 3600

@Suite struct Auto {
    @Test func kentekenKrijgtStreepjes() {
        #expect(LicensePlate.formatted("z999zz") == "Z-999-ZZ")
        #expect(LicensePlate.formatted("99-zz 99") == "99-ZZ-99")
        #expect(LicensePlate.formatted("ZZZZ99") == "ZZ-ZZ-99")
        #expect(LicensePlate.formatted("99zzz9") == "99-ZZZ-9")
        #expect(!LicensePlate.isValid("Z-999-Z"))
    }
}

@Suite struct Schatting {
    private func trip(_ start: Double, hours: Double, km: Double) -> Trip {
        var trip = Trip(startedAt: t0 + start * hour)
        trip.endedAt = trip.startedAt + hours * hour
        trip.gpsMeters = km * 1000
        return trip
    }

    @Test func standTeltRittenNaDeLaatsteInvoerBij() {
        var first = trip(0, hours: 1, km: 80)
        first.startOdometer = 1000
        first.endOdometer = 1082
        #expect(CarEstimate.odometer(trips: [trip(5, hours: 1, km: 50), first], refuels: [], now: t0 + 10 * hour) == 1132)
        #expect(CarEstimate.odometer(trips: [trip(0, hours: 1, km: 5)], refuels: [], now: t0) == nil)
    }

    @Test func tankenHalverwegeTeltAlleenHetStukErna() {
        let refuel = Refuel(date: t0 + 2 * hour, liters: 30, odometer: 5000)
        #expect(CarEstimate.odometer(trips: [trip(0, hours: 4, km: 400)], refuels: [refuel], now: t0 + 10 * hour) == 5200)
        var active = trip(0, hours: 0, km: 300)
        active.endedAt = nil
        #expect(CarEstimate.odometer(trips: [], refuels: [refuel], active: active, now: t0 + 3 * hour) == 5100)
    }

    @Test func metStappenTeltWatNaHetMomentEchtIsGereden() {
        // Een uur rijden, anderhalf uur stil, dan een half uur rijden.
        var stops = trip(0, hours: 3, km: 200)
        stops.progress = [3600, 150_000, 9000, 150_000, 10_800, 200_000]
        func driven(since: Double, until: Double? = nil) -> Double {
            CarEstimate.driven(since: t0 + since * hour, until: until.map { t0 + $0 * hour }, trips: [stops], now: t0 + 10 * hour)
        }
        #expect(driven(since: 1) == 50 && driven(since: 2) == 50)
        #expect(driven(since: 0.5) == 125)
        #expect(driven(since: -1) == 200 && driven(since: 0, until: 1) == 150)
        #expect(driven(since: 1, until: 2) == 0 && driven(since: 2, until: 1) == 0)
        #expect(driven(since: 3) == 0)
        // De teller gaat voor: de stappen geven alleen de verdeling.
        stops.startOdometer = 1000
        stops.endOdometer = 1220
        #expect(abs(driven(since: 1) - 55) < 0.001)
    }

    @Test func naDeLaatsteStapStaatDeAutoStil() {
        var open = trip(0, hours: 0, km: 80)
        open.endedAt = nil
        open.progress = [1800, 80_000]
        #expect(CarEstimate.driven(since: t0 + 900, trips: [open], now: t0 + 2 * hour) == 40)
        #expect(CarEstimate.driven(since: t0 + hour, trips: [open], now: t0 + 2 * hour) == 0)
    }

    @Test(arguments: [nil, [], [600, 0], [600]] as [[Int]?])
    func zonderBruikbareStappenTeltDeTijd(progress: [Int]?) {
        var old = trip(0, hours: 2, km: 100)
        old.progress = progress
        #expect(CarEstimate.driven(since: t0 + hour, trips: [old], now: t0 + 3 * hour) == 50)
    }

    @Test func stappenZijnNietVerplichtInOudeBestanden() throws {
        var saved = trip(0, hours: 1, km: 10)
        let plain = try JSONEncoder().encode(saved)
        #expect(!String(decoding: plain, as: UTF8.self).contains("progress"))
        #expect(try JSONDecoder().decode(Trip.self, from: plain).progress == nil)
        saved.progress = [60, 10_000]
        #expect(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(saved)) == saved)
    }

    @Test func bereikUitEigenVerbruik() throws {
        let refuels = [Refuel(date: t0, liters: 35, odometer: 1000), Refuel(date: t0 + hour, liters: 30, odometer: 1500)]
        var car = Car()
        car.tankLiters = 40
        func current(_ refuels: [Refuel], km: Double) -> CarEstimate.Fuel? {
            CarEstimate.current(car: car, trips: [trip(2, hours: 1, km: km)], refuels: refuels, now: t0 + 10 * hour)
        }
        let fuel = try #require(current(refuels, km: 200))
        #expect(abs((fuel.liters ?? -1) - 28) < 0.001)
        #expect(abs((fuel.level ?? -1) - 0.7) < 0.001)
        #expect(abs(fuel.rangeKm - 466.67) < 0.01)
        #expect(current(refuels, km: 7500)?.rangeKm == 0)
        #expect(current([refuels[0]], km: 200) == nil)
    }

    @Test func onderwegVolgtDeMeterHetBereik() throws {
        let refuels = [Refuel(date: t0, liters: 35, odometer: 1000), Refuel(date: t0 + hour, liters: 30, odometer: 1500)]
        let fuel = try #require(CarEstimate.fuel(rangeKm: 200, refuels: refuels, tankLiters: 40))
        #expect(abs((fuel.liters ?? -1) - 12) < 0.001)
        #expect(abs((fuel.level ?? -1) - 0.3) < 0.001)
        #expect(CarEstimate.fuel(rangeKm: -5, refuels: refuels, tankLiters: 40)?.level == 0)
        #expect(CarEstimate.fuel(rangeKm: 200, refuels: [], tankLiters: 40) == nil)
    }

    @Test func teTankenIsDeLegeRuimte() {
        func fuel(_ liters: Double) -> CarEstimate.Fuel { .init(liters: liters, level: liters / 40, rangeKm: liters * 16) }
        #expect(CarEstimate.litersToFill(fuel: fuel(12), tankLiters: 40) == 28)
        #expect(CarEstimate.litersToFill(fuel: fuel(35), tankLiters: 40) == 5)
        #expect(CarEstimate.litersToFill(fuel: fuel(36), tankLiters: 40) == 30)
        #expect(CarEstimate.litersToFill(fuel: nil, tankLiters: 40) == 30)
    }

    @Test func laatsteMaandenMetNullen() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        let months = Statistics.recentMonths([trip(0, hours: 1, km: 90), trip(-24 * 60, hours: 1, km: 10)], count: 3, now: t0, calendar: calendar)
        #expect(months.map(\.km) == [10, 0, 90])
    }
}
