import Foundation

// Rekenregels achter de indeling van de schermen: wat er getoond wordt, en in welke woorden.

public extension Dutch {
    /// "17:05–17:42". Zonder einde alleen de begintijd.
    static func times(_ start: Date, _ end: Date?, timeZone: TimeZone = .current) -> String {
        clock(start, timeZone: timeZone) + (end.map { "–\(clock($0, timeZone: timeZone))" } ?? "")
    }

    /// "16 dec", en met het jaar erbij als dat niet dit jaar is.
    static func shortDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        format(date, calendar.isDate(date, equalTo: now, toGranularity: .year) ? "d MMM" : "d MMM yyyy", calendar.timeZone)
    }

    /// "Vandaag", "Gisteren" of de korte datum.
    static func relativeDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Vandaag" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Gisteren" }
        return shortDay(date, now: now, calendar: calendar)
    }
}

/// Een kopje in de rittenlijst met de ritten eronder.
public struct TripSection: Equatable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case today, yesterday
        /// Met het begin van de maand.
        case month(Date)
    }

    public var kind: Kind
    public var trips: [Trip]
    /// Bij een maand: alle ritten van die maand, ook die onder Vandaag en Gisteren staan.
    public var km: Double
    public var includesToday = false
    public var includesYesterday = false
    public var id: Kind { kind }

    /// Zegt bij een maand dat het totaal meer telt dan de regels eronder.
    public var note: String? {
        switch (includesToday, includesYesterday) {
        case (true, true): "Totaal met vandaag en gisteren"
        case (true, false): "Totaal met vandaag"
        case (false, true): "Totaal met gisteren"
        case (false, false): nil
        }
    }

    /// Vandaag, gisteren en dan per maand, nieuwste eerst. Een rit hoort bij de dag waarop hij begon.
    public static func make(_ trips: [Trip], now: Date, calendar: Calendar) -> [TripSection] {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        var today = TripSection(kind: .today, trips: [], km: 0)
        var before = TripSection(kind: .yesterday, trips: [], km: 0)
        var months: [Date: TripSection] = [:]
        for trip in trips.sorted(by: { $0.startedAt > $1.startedAt }) {
            let start = calendar.dateInterval(of: .month, for: trip.startedAt)?.start ?? trip.startedAt
            var month = months[start] ?? TripSection(kind: .month(start), trips: [], km: 0)
            month.km += trip.distanceKm
            if calendar.isDate(trip.startedAt, inSameDayAs: now) {
                today.trips.append(trip)
                today.km += trip.distanceKm
                month.includesToday = true
            } else if calendar.isDate(trip.startedAt, inSameDayAs: yesterday) {
                before.trips.append(trip)
                before.km += trip.distanceKm
                month.includesYesterday = true
            } else {
                month.trips.append(trip)
            }
            months[start] = month
        }
        return [today, before].filter { !$0.trips.isEmpty } + months.sorted { $0.key > $1.key }.map(\.value)
    }
}

/// Nakijken als lijst: wat er voorgesteld wordt en wat *Alles klopt* bewaart.
public enum TripReview {
    public static func proposal(for trip: Trip, places: [KnownPlace], history: [Trip]) -> TripPurpose {
        PlaceRules.suggestedPurpose(for: trip, places: places, history: history) ?? trip.purpose
    }

    /// Alleen ritten die nog open staan. Wat je intussen in de rit zelf bevestigde, blijft zoals het is.
    public static func apply(_ purposes: [UUID: TripPurpose], to trips: [Trip]) -> [Trip] {
        trips.map { trip in
            guard trip.needsReview, let purpose = purposes[trip.id] else { return trip }
            var trip = trip
            trip.purpose = purpose
            trip.needsReview = false
            return trip
        }
    }
}

public extension PersonalUse {
    /// "Nog 70 km" of "30 km boven de grens".
    var leftText: String {
        let left = limitKm - wholeKm
        return left < 0 ? "\(Dutch.number(-left)) km boven de grens" : "Nog \(Dutch.number(left)) km"
    }
}

/// Wat er onder de kilometerstand staat: gemeten, geschat of nog leeg.
public enum OdometerNote {
    public static func text(trips: [Trip], refuels: [Refuel], car: Car, active: Trip? = nil, now: Date, calendar: Calendar) -> String {
        let all = trips + (active.map { [$0] } ?? [])
        guard let last = CarEstimate.lastReading(trips: all, refuels: refuels, car: car) else { return "Tik om in te vullen" }
        let day = Dutch.shortDay(last.date, now: now, calendar: calendar)
        // Onder een halve kilometer verandert het getal niet.
        return CarEstimate.driven(since: last.date, trips: all, now: now) < 0.5 ? "Gemeten \(day)" : "Schatting, gemeten \(day)"
    }
}

/// De tegel *Volgende beurt*: groot wat het eerst komt, het andere eronder.
public struct ServiceSummary: Equatable, Sendable {
    public var value: String
    public var caption: String
    public var status: DueStatus?

    public init(_ plan: ServicePlan, odometer: Int?, now: Date, calendar: Calendar) {
        status = GarageReminders.serviceStatus(plan, odometer: odometer, now: now, calendar: calendar)
        let kmLeft = plan.km.flatMap { km in odometer.map { km - $0 } }
        let days = plan.date.map { GarageReminders.days(until: $0, now: now, calendar: calendar) }
        let byKm = plan.km.map { "bij \(Dutch.number(Double($0))) km" }
        let byDate = plan.date.map { "uiterlijk \(Dutch.shortDay($0, now: now, calendar: calendar))" }

        // Het dringendste eerst. Zijn ze even dringend, dan telt welke zijn eigen waarschuwingsgrens het dichtst nadert.
        let kmFirst: Bool
        if let kmLeft, let days, let date = plan.date, let km = plan.km {
            let kmStatus = GarageReminders.serviceStatus(ServicePlan(km: km), odometer: odometer, now: now, calendar: calendar) ?? .good
            let dateStatus = GarageReminders.serviceStatus(ServicePlan(date: date), odometer: nil, now: now, calendar: calendar) ?? .good
            kmFirst = kmStatus != dateStatus ? kmStatus > dateStatus
                : Double(kmLeft) / Double(GarageReminders.kmMargin) <= Double(days) / 30
        } else {
            kmFirst = kmLeft != nil || (days == nil && plan.km != nil)
        }

        if kmFirst, let km = plan.km {
            if let kmLeft {
                value = kmLeft < 0 ? "Nu nodig" : "\(Dutch.number(Double(kmLeft))) km"
                let first = kmLeft < 0 ? "Was bij \(Dutch.number(Double(km))) km" : "Te gaan"
                caption = byDate.map { "\(first), of \($0)" } ?? (kmLeft < 0 ? first : "Bij \(Dutch.number(Double(km))) km")
            } else {
                value = "\(Dutch.number(Double(km))) km"
                caption = "Volgende beurt bij deze stand"
            }
        } else if let date = plan.date, let days {
            let day = Dutch.shortDay(date, now: now, calendar: calendar)
            value = days < 0 ? "Nu nodig" : days < 90 ? "\(days) \(days == 1 ? "dag" : "dagen")" : day
            let first = days < 0 ? "Was uiterlijk \(day)" : days < 90 ? "Uiterlijk \(day)" : "Uiterlijk op"
            caption = byKm.map { "\(first), of \($0)" } ?? first
        } else {
            value = "–"
            caption = "Nog niet ingevuld"
        }
    }
}

/// Wat er op het beginscherm uit de bestanden van Volkswagen komt. Alleen wat echt iets zegt.
public struct PortalHighlights: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var title: String
        public var value: String
    }

    public static let valueLimit = 6

    public var warnings: [Item] = []
    public var values: [Item] = []
    /// "Gemeten op 16 dec 2026", of van wanneer tot wanneer.
    public var measured = ""

    public init(_ fields: [PortalField], timeZone: TimeZone = .current) {
        let miles = PortalData.usesMiles(fields)
        let sorted = fields.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        var used: [PortalField] = []
        func item(_ field: PortalField, _ title: String) -> Item { Item(title: title, value: PortalData.display(field, miles: miles)) }

        for field in sorted where PortalData.group(field.name) == .warnings && field.value.lowercased() == "true" {
            warnings.append(item(field, Self.warningTitle(field.name)))
            used.append(field)
        }

        // Eerst wat open staat, dan het onderhoud, de olie en het verbruik.
        let open = sorted.filter { field in
            let words = PortalData.words(field.name)
            return words.contains("open") && words.contains(where: { ["door", "window", "trunk", "hood", "roof", "sunroof"].contains($0) })
                && ["true", "open"].contains(field.value.lowercased())
        }.map { ($0, PortalData.title($0.name)) }
        for (field, title) in open.prefix(Self.valueLimit) {
            values.append(item(field, title))
            used.append(field)
        }
        func add(_ title: String, _ names: String...) {
            let found = names.compactMap { name in sorted.first { $0.name == name } }
            guard !found.isEmpty, values.count < Self.valueLimit else { return }
            values.append(Item(title: title, value: found.map { PortalData.display($0, miles: miles) }.joined(separator: " · ")))
            used += found
        }
        add("Inspectie", "maintenance_interval_distance_until_inspection", "maintenance_interval__time_until_inspection")
        add("Olie verversen", "maintenance_interval_distance_until_oil_change", "maintenance_interval__time_until_oil_change")
        add("Oliepeil", "oil_level_actual_level")
        add("Verbruik sinds vertrek", "short_term_data_average_fuel_consumption")
        add("Verbruik sinds tanken", "cycle_data_average_fuel_consumption")
        add("Verbruik lange termijn", "long_term_data_average_fuel_consumption")

        let dates = (used.isEmpty ? fields : used).compactMap(\.measuredAt)
        if let first = dates.min(), let last = dates.max() {
            let from = Dutch.day(first, timeZone: timeZone), to = Dutch.day(last, timeZone: timeZone)
            measured = from == to ? "Gemeten op \(to)" : "Gemeten tussen \(from) en \(to)"
        } else {
            measured = "Meetmoment onbekend"
        }
    }
}

extension PortalHighlights {
    /// Alleen woorden die maar één ding kunnen betekenen. De rest houdt de veldnaam van Volkswagen.
    static func warningTitle(_ name: String) -> String {
        let words = PortalData.words(name)
        func has(_ all: String...) -> Bool { all.allSatisfy(words.contains) }
        if has("washer", "fluid") { return "Ruitenvloeistof" }
        if has("oil", "level") { return "Oliepeil" }
        if has("tyre", "pressure") || has("tire", "pressure") { return "Bandenspanning" }
        return PortalData.title(name)
    }
}

/// Wat er nog ingesteld moet worden.
public enum SetupItem: CaseIterable, Sendable {
    case automaticTrips, vehicle, backup

    public static func open(lastStartShortcut: Date?, plate: String, hasVehicleDetails: Bool, backupIsOn: Bool) -> [SetupItem] {
        allCases.filter { item in
            switch item {
            case .automaticTrips: lastStartShortcut == nil
            case .vehicle: !LicensePlate.isValid(plate) || !hasVehicleDetails
            case .backup: !backupIsOn
            }
        }
    }
}

/// De waarschuwing bovenaan die je niet kunt wegdrukken, omdat ritten anders stil ontbreken.
public enum HomeWarning: Equatable, Sendable {
    case locationOff, locationImprecise
    case shortcutQuiet(since: Date)

    public static let quietDays = 14

    /// `locationRefused`: toestemming geweigerd of beperkt. Nog niet gevraagd telt niet.
    public static func current(locationRefused: Bool, hasLocationAccess: Bool, isPrecise: Bool, lastStartShortcut: Date?,
                               now: Date, calendar: Calendar) -> HomeWarning? {
        if locationRefused { return .locationOff }
        if hasLocationAccess, !isPrecise { return .locationImprecise }
        guard let last = lastStartShortcut, GarageReminders.days(until: now, now: last, calendar: calendar) >= quietDays else { return nil }
        return .shortcutQuiet(since: last)
    }

    public func text(now: Date, calendar: Calendar) -> String {
        switch self {
        case .locationOff: "Locatie staat uit. De app kan je ritten niet meten."
        case .locationImprecise: "Exacte locatie staat uit. Je kilometers kloppen dan niet."
        case .shortcutQuiet(let since):
            "Ritten vanzelf werkte voor het laatst op \(Dutch.shortDay(since, now: now, calendar: calendar)). Klopt dat?"
        }
    }
}
