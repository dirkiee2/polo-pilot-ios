import Foundation
import Testing
@testable import PoloCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    return calendar
}()

private func day(_ month: Int, _ day: Int, year: Int = 2030, hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

private func trip(_ date: Date, km: Double) -> Trip {
    var trip = Trip(startedAt: date)
    trip.endedAt = date + 3600
    trip.gpsMeters = km * 1000
    return trip
}

private let march = DateInterval(start: day(3, 1, hour: 0), end: day(4, 1, hour: 0))
private let year = DateInterval(start: day(1, 1, hour: 0), end: day(1, 1, year: 2031, hour: 0))

@Suite struct Kosten {
    @Test func maandTeltAllesEnVerdeeltTerugkerendeKosten() {
        let garage = GarageData(entries: [MaintenanceEntry(date: day(3, 4), cost: 200), MaintenanceEntry(date: day(2, 4), cost: 999)],
                                expenses: [Expense(kind: .insurance, amount: 50, date: day(1, 15), repeats: .monthly),
                                           Expense(kind: .tax, amount: 90, date: day(2, 1), repeats: .quarterly),
                                           Expense(kind: .vignette, amount: 10, date: day(3, 2)),
                                           Expense(kind: .insurance, amount: 120, date: day(4, 1), repeats: .yearly)])
        let summary = CarCosts.summary(trips: [trip(day(3, 3), km: 500), trip(day(2, 3), km: 900)],
                                       refuels: [Refuel(date: day(3, 5), liters: 30, total: 60), Refuel(date: day(3, 6), liters: 10)],
                                       garage: garage, interval: march, now: day(3, 20), calendar: calendar)
        #expect(summary.byCategory == [.fuel: 60, .maintenance: 200, .fixed: 80, .road: 10])
        #expect(summary.total == 350)
        #expect(summary.perKm == 0.7)
        #expect(summary.fuelIsIncomplete)
    }

    @Test func jaarTeltAlleenBegonnenMaandenTotDeEinddatum() {
        let garage = GarageData(expenses: [Expense(amount: 120, date: day(1, 1), repeats: .yearly),
                                           Expense(amount: 5, date: day(11, 1, year: 2029), repeats: .monthly, endDate: day(2, 20)),
                                           Expense(amount: 40, date: day(9, 1))])
        let summary = CarCosts.summary(trips: [trip(day(1, 2), km: 99)], refuels: [], garage: garage, interval: year,
                                       now: day(4, 10), calendar: calendar)
        // Vier maanden van 10 en twee maanden van 5. September is nog niet geweest.
        #expect(summary.total == 50)
        #expect(summary.perKm == nil)
        #expect(summary.bars.map(\.month) == [day(1, 1, hour: 0), day(2, 1, hour: 0), day(3, 1, hour: 0), day(4, 1, hour: 0)])
    }
}

@Suite struct Herinneringen {
    private func car(apk: Date? = nil, km: Int? = nil, date: Date? = nil) -> Car {
        var car = Car()
        car.inspectionDue = apk
        car.serviceKm = km
        car.serviceDate = date
        return car
    }

    @Test func apkEnDatumOmTienUur() {
        let now = day(1, 1)
        let list = GarageReminders.upcoming(car: car(apk: day(6, 30), date: day(5, 31)), odometer: nil, now: now, calendar: calendar)
        #expect(list.map(\.id) == ["garage-apk-60", "garage-apk-30", "garage-beurt-datum"])
        #expect(list.map(\.date) == [day(5, 1, hour: 10), day(5, 31, hour: 10), day(5, 1, hour: 10)])
        // Wat voorbij is, wordt niet meer gepland.
        let late = GarageReminders.upcoming(car: car(apk: day(6, 30)), odometer: nil, now: day(5, 2), calendar: calendar)
        #expect(late.map(\.id) == ["garage-apk-30"])
    }

    @Test func kilometersVanaf1500EnMaarEenKeer() {
        let now = day(3, 1, hour: 11)
        #expect(GarageReminders.upcoming(car: car(km: 50_000), odometer: 48_499, now: now, calendar: calendar).isEmpty)
        #expect(GarageReminders.upcoming(car: car(km: 50_000), odometer: nil, now: now, calendar: calendar).isEmpty)
        let list = GarageReminders.upcoming(car: car(km: 50_000), odometer: 48_500, now: now, calendar: calendar)
        #expect(list.map(\.date) == [day(3, 2, hour: 10)])
        let early = GarageReminders.upcoming(car: car(km: 50_000), odometer: 50_100, now: day(3, 1, hour: 8), calendar: calendar)
        #expect(early.map(\.date) == [day(3, 1, hour: 10)])
        // Eenmaal afgegaan komt hij niet elke dag terug.
        #expect(GarageReminders.upcoming(car: car(km: 50_000), odometer: 49_000, kmPlanned: day(3, 2, hour: 10),
                                         now: day(3, 3), calendar: calendar).isEmpty)
    }

    @Test func statusMetTekst() {
        let now = day(3, 1)
        #expect(GarageReminders.inspectionStatus(day(2, 28), now: now, calendar: calendar) == .late)
        #expect(GarageReminders.inspectionStatus(day(3, 1), now: now, calendar: calendar) == .soon)
        #expect(GarageReminders.inspectionStatus(day(4, 30), now: now, calendar: calendar) == .soon)
        #expect(GarageReminders.inspectionStatus(day(5, 1), now: now, calendar: calendar) == .good)
        func status(_ plan: ServicePlan, _ odometer: Int?) -> DueStatus? {
            GarageReminders.serviceStatus(plan, odometer: odometer, now: now, calendar: calendar)
        }
        #expect(status(ServicePlan(), 1000) == nil)
        #expect(status(ServicePlan(km: 5000), nil) == nil)
        #expect(status(ServicePlan(km: 5000), 3000) == .good)
        #expect(status(ServicePlan(km: 5000), 3500) == .soon)
        #expect(status(ServicePlan(km: 5000, date: day(12, 1)), 5001) == .late)
        #expect(status(ServicePlan(km: 50_000, date: day(3, 20)), 1000) == .soon)
    }
}

@Suite struct Garagegegevens {
    private let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    @Test func ontbrekendeVeldenKrijgenDeStandaardwaarde() throws {
        func read<T: Decodable>(_ type: T.Type, _ text: String) throws -> T { try JSONDecoder().decode(type, from: Data(text.utf8)) }
        #expect(try read(GarageData.self, "{}").isEmpty)
        let entry = #"{"id":"00000000-0000-0000-0000-000000000001","date":0,"kind":"onbekend"}"#
        #expect(try read(MaintenanceEntry.self, entry).kind == .other)
        let expense = #"{"id":"00000000-0000-0000-0000-000000000001","date":0,"amount":5}"#
        #expect(try read(Expense.self, expense).repeats == .none)
        // Een auto van voor de datum van de volgende beurt.
        #expect(try read(Car.self, #"{"serviceKm":1}"#).serviceDate == nil)
    }

    @Test func samenvoegenLaatBestaandeStaan() {
        var mine = GarageData(entries: [MaintenanceEntry(id: id, date: day(1, 1), note: "van mij")])
        mine.glovebox.oil = "5W-30"
        var other = GarageData(entries: [MaintenanceEntry(id: id, date: day(1, 1), note: "uit de back-up"),
                                         MaintenanceEntry(date: day(2, 1))])
        other.glovebox.oil = "0W-20"
        other.glovebox.tireSize = "185/65 R15"
        other.glovebox.documents = [Glovebox.Document(id: id, name: "Polis", fileName: "polis.pdf")]
        let merged = mine.merged(with: other)
        #expect(merged.entries.count == 2)
        #expect(merged.entries.last?.note == "van mij")
        #expect(merged.glovebox.oil == "5W-30")
        #expect(merged.glovebox.tireSize == "185/65 R15")
        #expect(merged.attachmentNames == ["polis.pdf"])
        #expect(merged.merged(with: other) == merged)
    }

    @Test func backupMetEnZonderGarage() throws {
        let old = #"{"version":1,"createdAt":0,"trips":[],"refuels":[],"routes":{}}"#
        let backup = try Backup.decode(Data(old.utf8))
        #expect(backup.garage == nil && backup.documents == nil)
        let new = Backup(createdAt: day(1, 1), trips: [], refuels: [], car: nil, routes: [:], photo: nil,
                         garage: GarageData(expenses: [Expense(amount: 1, date: day(1, 1))]), documents: ["a.pdf": Data([1])])
        #expect(try Backup.decode(new.encoded()) == new)
    }

    @Test func profieldiepte() {
        #expect(Tread.verdict([]) == nil)
        #expect(Tread.verdict([6, 6, 1.5, 6]) == .illegal)
        #expect(Tread.verdict([1.6, 6]) == .replace)
        #expect(Tread.verdict([4, 6]) == .replaceWinter)
        #expect(Tread.verdict([4.5, 6]) == .fine)
    }
}
