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
        #expect(VehicleRecord.url(plate: "Z&a=1") == nil)
    }

    @Test func leestRdw() throws {
        let json = #"[{"merk":"VOLKSWAGEN","handelsbenaming":"POLO","eerste_kleur":"GRIJS","vervaldatum_apk":"20270325","openstaande_terugroepactie_indicator":"Nee","extra":"x"}]"#
        let record = try #require(try VehicleRecord.decode(Data(json.utf8)))
        #expect(record.model == "Volkswagen Polo")
        #expect(record.color == "grijs")
        #expect(record.inspectionDue.map { Dutch.day($0, timeZone: TimeZone(identifier: "Europe/Amsterdam")!) } == "25 mrt 2027")
        #expect(!record.hasRecall)
        #expect(try VehicleRecord.decode(Data("[]".utf8)) == nil)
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

    @Test func bereikUitEigenVerbruik() throws {
        let refuels = [Refuel(date: t0, liters: 35, odometer: 1000), Refuel(date: t0 + hour, liters: 30, odometer: 1500)]
        let fuel = try #require(CarEstimate.fuel(refuels: refuels, odometer: 1700, tankLiters: 40))
        #expect(abs(fuel.liters - 28) < 0.001)
        #expect(abs(fuel.level - 0.7) < 0.001)
        #expect(abs(fuel.rangeKm - 466.67) < 0.01)
        #expect(CarEstimate.fuel(refuels: refuels, odometer: 9000, tankLiters: 40)?.rangeKm == 0)
        #expect(CarEstimate.fuel(refuels: [refuels[0]], odometer: 1700, tankLiters: 40) == nil)
    }

    @Test func onderwegVolgtDeMeterHetBereik() throws {
        let refuels = [Refuel(date: t0, liters: 35, odometer: 1000), Refuel(date: t0 + hour, liters: 30, odometer: 1500)]
        let fuel = try #require(CarEstimate.fuel(rangeKm: 200, refuels: refuels, tankLiters: 40))
        #expect(abs(fuel.liters - 12) < 0.001)
        #expect(abs(fuel.level - 0.3) < 0.001)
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
