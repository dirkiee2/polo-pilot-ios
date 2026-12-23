import Foundation
import Testing
@testable import PoloCore

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    return calendar
}

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func days(_ count: Double) -> Date { now.addingTimeInterval(count * 86_400) }

@Suite struct WidgetCarTests {
    @Test func legeGegevensBlijvenOnbekend() throws {
        let empty = WidgetCar(trips: [], car: Car(), odometer: nil, fuel: nil, now: now, calendar: calendar)
        #expect(empty.kmThisMonth(at: now, calendar: calendar) == nil)
        #expect(empty.nextDue(at: now, calendar: calendar) == nil)
        #expect(try JSONDecoder().decode(WidgetCar.self, from: Data("{}".utf8)) == WidgetCar())
    }

    @Test func kilometersVanDeMaandVervallenInEenNieuweMaand() {
        var trip = Trip(startedAt: now)
        trip.gpsMeters = 42_000
        let car = WidgetCar(trips: [trip], car: Car(), odometer: 48_000, fuel: CarEstimate.Fuel(liters: 20, level: 0.5, rangeKm: 333.9),
                            now: now, calendar: calendar)
        #expect(car.rangeKm == 333)
        #expect(car.kmThisMonth(at: now, calendar: calendar) == 42)
        #expect(car.kmThisMonth(at: days(40), calendar: calendar) == 0)
    }

    @Test func eerstvolgendeIsDeVroegsteDatum() {
        var car = WidgetCar()
        car.inspectionDue = days(100)
        car.serviceDate = days(50)
        #expect(car.nextDue(at: now, calendar: calendar)?.kind == .service)
        car.serviceDate = days(200)
        #expect(car.nextDue(at: now, calendar: calendar)?.kind == .inspection)
    }

    @Test func kilometersGaanVoorAlsDeBeurtBijnaIs() {
        var car = WidgetCar()
        car.inspectionDue = days(10)
        car.serviceKm = 60_000
        car.odometer = 59_000
        let due = car.nextDue(at: now, calendar: calendar)
        #expect(due?.kmLeft == 1000)
        #expect(due?.text() == "Over 1.000 km")
        // Een verlopen APK is dringender.
        car.inspectionDue = days(-1)
        #expect(car.nextDue(at: now, calendar: calendar)?.text() == "Verlopen")
    }

    @Test func beurtZonderStandOfDatum() {
        var car = WidgetCar()
        car.serviceKm = 60_000
        #expect(car.nextDue(at: now, calendar: calendar)?.text() == "Bij 60.000 km")
    }
}
