import Foundation
import Testing
@testable import PoloCore

private let zone = TimeZone(identifier: "Europe/Amsterdam")!

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func trip(_ start: Date, km: Double = 10, review: Bool = false) -> Trip {
    var trip = Trip(startedAt: start)
    trip.endedAt = start.addingTimeInterval(1800)
    trip.gpsMeters = km * 1000
    trip.needsReview = review
    return trip
}

@Suite struct RittenGroeperen {
    @Test func vandaagGisterenEnDanPerMaand() {
        let now = date(2026, 12, 16, 9)
        let trips = [trip(date(2026, 11, 30), km: 1), trip(date(2026, 12, 2), km: 2), trip(date(2026, 12, 15, 23, 59), km: 4),
                     trip(date(2026, 12, 16, 0, 0), km: 8)]
        let sections = TripSection.make(trips, now: now, calendar: calendar)
        #expect(sections.map(\.kind) == [.today, .yesterday, .month(date(2026, 12, 1, 0)), .month(date(2026, 11, 1, 0))])
        #expect(sections.map(\.km) == [8, 4, 14, 1])
        #expect(sections.map(\.trips.count) == [1, 1, 1, 1])
        #expect(sections[2].note == "Totaal met vandaag en gisteren")
        #expect(sections[3].note == nil)
    }

    @Test func gisterenInDeVorigeMaand() {
        let sections = TripSection.make([trip(date(2026, 12, 31, 22), km: 5), trip(date(2027, 1, 1, 1), km: 3)],
                                        now: date(2027, 1, 1, 8), calendar: calendar)
        // Alles staat al onder Vandaag en Gisteren, maar de maandtotalen blijven zichtbaar.
        #expect(sections.map(\.kind) == [.today, .yesterday, .month(date(2027, 1, 1, 0)), .month(date(2026, 12, 1, 0))])
        #expect(sections[2].trips.isEmpty && sections[2].km == 3 && sections[2].note == "Totaal met vandaag")
        #expect(sections[3].trips.isEmpty && sections[3].km == 5 && sections[3].note == "Totaal met gisteren")
    }

    @Test func deTijdzoneBepaaltDeDag() {
        // 23:30 in Amsterdam is in UTC nog de vorige dag.
        let late = trip(date(2026, 6, 10, 0, 30))
        var utc = calendar
        utc.timeZone = TimeZone(identifier: "UTC")!
        #expect(TripSection.make([late], now: date(2026, 6, 10, 9), calendar: calendar).first?.kind == .today)
        #expect(TripSection.make([late], now: date(2026, 6, 10, 9), calendar: utc).first?.kind == .yesterday)
    }

    @Test func dagenEnTijdenInWoorden() {
        let now = date(2026, 12, 16, 9)
        #expect(Dutch.relativeDay(date(2026, 12, 16, 1), now: now, calendar: calendar) == "Vandaag")
        #expect(Dutch.relativeDay(date(2026, 12, 15), now: now, calendar: calendar) == "Gisteren")
        #expect(Dutch.relativeDay(date(2026, 12, 3), now: now, calendar: calendar) == "3 dec")
        #expect(Dutch.relativeDay(date(2025, 12, 3), now: now, calendar: calendar) == "3 dec 2025")
        #expect(Dutch.times(date(2026, 12, 16, 17, 5), date(2026, 12, 16, 17, 42), timeZone: zone) == "17:05–17:42")
        #expect(Dutch.times(date(2026, 12, 16, 17, 5), nil, timeZone: zone) == "17:05")
    }

    @Test func weekBegintOpMaandag() {
        // 20 december 2026 is een zondag.
        var american = calendar
        american.firstWeekday = 1
        let week = StatsPeriod.week.interval(now: date(2026, 12, 20), calendar: american)
        #expect(week == DateInterval(start: date(2026, 12, 14, 0), end: date(2026, 12, 21, 0)))
        #expect(StatsPeriod.week.interval(offset: -1, now: date(2026, 12, 20), calendar: american)?.start == date(2026, 12, 7, 0))
        let stats = Statistics(trips: [trip(date(2026, 12, 13), km: 7), trip(date(2026, 12, 14, 0, 1), km: 9)], refuels: [],
                               interval: week, step: StatsPeriod.week.step, calendar: american)
        #expect(stats.km == 9)
    }
}

@Suite struct Nakijken {
    @Test func allesKloptRaaktAlleenOpenRitten() {
        let open = trip(date(2026, 12, 1), review: true), done = trip(date(2026, 12, 2))
        let other = trip(date(2026, 12, 3), review: true)
        let result = TripReview.apply([open.id: .business, done.id: .business], to: [open, done, other])
        #expect(result[0].purpose == .business && !result[0].needsReview)
        #expect(result[1] == done)
        #expect(result[2] == other)
    }

    @Test func zonderVoorstelGeldtDeHuidigeSoort() {
        var open = trip(date(2026, 12, 1), review: true)
        open.purpose = .business
        #expect(TripReview.proposal(for: open, places: [], history: []) == .business)
    }

    @Test func watErOverIsVanDeGrens() {
        var use = PersonalUse(trips: [trip(date(2026, 3, 1), km: 430)], year: 2026, calendar: calendar)
        #expect(use.leftText == "Nog 70 km")
        use = PersonalUse(trips: [trip(date(2026, 3, 1), km: 530)], year: 2026, calendar: calendar)
        #expect(use.leftText == "30 km boven de grens")
    }
}

@Suite struct Beginscherm {
    private let now = date(2026, 12, 16, 9)

    @Test func herkomstVanDeKilometerstand() {
        var car = Car()
        #expect(OdometerNote.text(trips: [], refuels: [], car: car, now: now, calendar: calendar) == "Tik om in te vullen")
        car.odometerReading = 48_000
        car.odometerReadAt = date(2026, 12, 10)
        #expect(OdometerNote.text(trips: [trip(date(2026, 12, 9))], refuels: [], car: car, now: now, calendar: calendar) == "Gemeten 10 dec")
        #expect(OdometerNote.text(trips: [trip(date(2026, 12, 11))], refuels: [], car: car, now: now, calendar: calendar)
                == "Schatting, gemeten 10 dec")
        var active = Trip(startedAt: date(2026, 12, 16, 8))
        active.gpsMeters = 3000
        #expect(OdometerNote.text(trips: [], refuels: [], car: car, active: active, now: now, calendar: calendar)
                == "Schatting, gemeten 10 dec")
    }

    private func summary(_ km: Int?, _ day: Date?, odometer: Int? = 47_512) -> ServiceSummary {
        ServiceSummary(ServicePlan(km: km, date: day), odometer: odometer, now: now, calendar: calendar)
    }

    @Test func beurtToontWatEerstKomt() {
        // De datum is dichtbij, de kilometers niet: dan verklaart de datum de status.
        let byDate = summary(60_000, date(2027, 1, 9))
        #expect(byDate.value == "24 dagen" && byDate.caption == "Uiterlijk 9 jan 2027, of bij 60.000 km" && byDate.status == .soon)
        let byKm = summary(48_000, date(2027, 9, 1))
        #expect(byKm.value == "488 km" && byKm.caption == "Te gaan, of uiterlijk 1 sep 2027" && byKm.status == .soon)
        let late = summary(47_000, nil)
        #expect(late.value == "Nu nodig" && late.caption == "Was bij 47.000 km" && late.status == .late)
        // Allebei ver weg: 12.488 km is ruim 8 grenzen, 200 dagen nog geen 7.
        #expect(summary(60_000, date(2027, 7, 4)).value == "4 jul 2027")
    }

    @Test func beurtZonderVolledigeGegevens() {
        #expect(summary(60_000, nil, odometer: nil).value == "60.000 km")
        #expect(summary(60_000, nil, odometer: nil).status == nil)
        #expect(summary(60_000, date(2027, 1, 9), odometer: nil).value == "24 dagen")
        #expect(summary(nil, nil).value == "–")
        #expect(summary(nil, date(2026, 12, 1)).value == "Nu nodig")
    }

    @Test func watErNogOpenStaat() {
        #expect(SetupItem.open(lastStartShortcut: nil, plate: "", hasVehicleDetails: false, backupIsOn: false) == SetupItem.allCases)
        #expect(SetupItem.open(lastStartShortcut: now, plate: "PO-LO-26", hasVehicleDetails: false, backupIsOn: true) == [.vehicle])
        #expect(SetupItem.open(lastStartShortcut: now, plate: "PO-LO-26", hasVehicleDetails: true, backupIsOn: true).isEmpty)
    }

    private func warning(refused: Bool = false, access: Bool = true, precise: Bool = true, last: Date?) -> HomeWarning? {
        HomeWarning.current(locationRefused: refused, hasLocationAccess: access, isPrecise: precise, lastStartShortcut: last,
                            now: now, calendar: calendar)
    }

    @Test func waarschuwingen() {
        #expect(warning(refused: true, access: false, last: nil) == .locationOff)
        #expect(warning(precise: false, last: nil) == .locationImprecise)
        // Nog niet om toestemming gevraagd is geen waarschuwing.
        #expect(warning(access: false, precise: false, last: nil) == nil)
        #expect(warning(last: date(2026, 12, 3)) == nil)
        let quiet = warning(last: date(2026, 12, 2, 23))
        #expect(quiet == .shortcutQuiet(since: date(2026, 12, 2, 23)))
        #expect(quiet?.text(now: now, calendar: calendar) == "Ritten vanzelf werkte voor het laatst op 2 dec. Klopt dat?")
    }
}

@Suite struct VolkswagenKaart {
    private let measured = date(2026, 12, 10)

    private func field(_ name: String, _ value: String, _ at: Date? = nil) -> PortalField {
        PortalField(name: name, value: value, measuredAt: at ?? measured)
    }

    @Test func alleenActieveWaarschuwingenEnNuttigeWaarden() {
        let card = PortalHighlights([field("washer_fluid_warning", "true"), field("oil_level_warning", "false"),
                                     field("door_open_status.front_left", "true"), field("window_open_status.front_left", "false"),
                                     field("long_term.average_fuel_consumption", "5.8"), field("driving_mode_state", "normal"),
                                     field("maintenance_interval_distance_until_inspection", "-11400")], timeZone: zone)
        #expect(card.warnings.map(\.title) == ["Ruitenvloeistof"])
        // Een onbekende waarschuwing houdt de naam van Volkswagen.
        #expect(PortalHighlights.warningTitle("coolant_warning") == "Coolant warning")
        #expect(card.warnings.map(\.value) == ["Ja"])
        #expect(card.values.map(\.title) == ["Door open status front left", "Inspectie, kilometers", "Gemiddeld verbruik, lange termijn"])
        // Geen eenheid bij het verbruik: die is niet zeker.
        #expect(card.values.map(\.value) == ["Ja", "nog 11.400 km", "5,8"])
        #expect(card.measured == "Gemeten op 10 dec 2026")
    }

    @Test func hooguitZesWaardenEnEerlijkOverHetMoment() {
        let open = (1...8).map { field("door_open_status.\($0)", "true", $0 == 1 ? date(2026, 12, 1) : nil) }
        let card = PortalHighlights(open, timeZone: zone)
        #expect(card.values.count == 6)
        #expect(card.measured == "Gemeten tussen 1 dec 2026 en 10 dec 2026")
        let empty = PortalHighlights([PortalField(name: "report_reason", value: "x")], timeZone: zone)
        #expect(empty.warnings.isEmpty && empty.values.isEmpty && empty.measured == "Meetmoment onbekend")
    }

    @Test func eenKnopVoorDeEerstvolgendeBeurt() {
        let data = CarData(odometer: .init(48_000, at: measured), inspectionKm: .init(11_000, at: measured),
                           inspectionDays: .init(20, at: measured), oilKm: .init(1_200, at: measured), oilDays: .init(40, at: measured))
        let plan = data.upcomingService(calendar: calendar)
        #expect(plan.km == 49_200)
        #expect(plan.date == date(2026, 12, 30))
        #expect(CarData().upcomingService(calendar: calendar) == ServicePlan())
    }
}
