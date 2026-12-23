import Foundation

/// Iets wat aan de auto is gedaan: een beurt, APK, banden of reparatie.
public struct MaintenanceEntry: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case service, inspection, tires, repair, other

        public var label: String {
            switch self {
            case .service: "Onderhoudsbeurt"
            case .inspection: "APK"
            case .tires: "Banden"
            case .repair: "Reparatie"
            case .other: "Anders"
            }
        }
    }

    public var id: UUID
    public var date: Date
    public var kind: Kind
    public var odometer: Int?
    public var cost: Double?
    public var garage: String
    public var note: String
    /// Profieldiepte in mm: links voor, rechts voor, links achter, rechts achter.
    public var treadDepths: [Double]?
    /// Bestandsnamen in de map met documenten.
    public var attachments: [String]

    public init(id: UUID = UUID(), date: Date, kind: Kind = .service, odometer: Int? = nil, cost: Double? = nil,
                garage: String = "", note: String = "", treadDepths: [Double]? = nil, attachments: [String] = []) {
        self.id = id
        self.date = date
        self.kind = kind
        self.odometer = odometer
        self.cost = cost
        self.garage = garage
        self.note = note
        self.treadDepths = treadDepths
        self.attachments = attachments
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        date = try values.decode(Date.self, forKey: .date)
        // Een soort uit een nieuwere versie mag de rest niet onleesbaar maken.
        kind = try values.decodeIfPresent(String.self, forKey: .kind).flatMap(Kind.init) ?? .other
        odometer = try values.decodeIfPresent(Int.self, forKey: .odometer)
        cost = try values.decodeIfPresent(Double.self, forKey: .cost)
        garage = try values.decodeIfPresent(String.self, forKey: .garage) ?? ""
        note = try values.decodeIfPresent(String.self, forKey: .note) ?? ""
        treadDepths = try values.decodeIfPresent([Double].self, forKey: .treadDepths)
        attachments = try values.decodeIfPresent([String].self, forKey: .attachments) ?? []
    }
}

/// Een uitgave buiten de pomp en het onderhoud, eenmalig of terugkerend.
public struct Expense: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case insurance, tax, toll, vignette, parking, wash, other

        public var label: String {
            switch self {
            case .insurance: "Verzekering"
            case .tax: "Wegenbelasting"
            case .toll: "Tol"
            case .vignette: "Vignet"
            case .parking: "Parkeren"
            case .wash: "Wassen"
            case .other: "Anders"
            }
        }
    }

    public enum Repeats: String, Codable, CaseIterable, Sendable {
        case none, monthly, quarterly, yearly

        public var label: String {
            switch self {
            case .none: "Eenmalig"
            case .monthly: "Elke maand"
            case .quarterly: "Elk kwartaal"
            case .yearly: "Elk jaar"
            }
        }

        /// Over hoeveel maanden het bedrag wordt verdeeld. `nil` bij eenmalig.
        public var months: Int? {
            switch self {
            case .none: nil
            case .monthly: 1
            case .quarterly: 3
            case .yearly: 12
            }
        }
    }

    public var id: UUID
    public var name: String
    public var kind: Kind
    public var amount: Double
    /// Bij een terugkerende uitgave de eerste keer.
    public var date: Date
    public var repeats: Repeats
    /// Tot en met deze maand. `nil` als het doorloopt.
    public var endDate: Date?

    public init(id: UUID = UUID(), name: String = "", kind: Kind = .other, amount: Double, date: Date,
                repeats: Repeats = .none, endDate: Date? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.amount = amount
        self.date = date
        self.repeats = repeats
        self.endDate = endDate
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        amount = try values.decode(Double.self, forKey: .amount)
        date = try values.decode(Date.self, forKey: .date)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        kind = try values.decodeIfPresent(String.self, forKey: .kind).flatMap(Kind.init) ?? .other
        repeats = try values.decodeIfPresent(String.self, forKey: .repeats).flatMap(Repeats.init) ?? .none
        endDate = try values.decodeIfPresent(Date.self, forKey: .endDate)
    }
}

/// Wat je bij pech of controle snel nodig hebt. Bewust zonder sleutelcode.
public struct Glovebox: Codable, Equatable, Sendable {
    public struct Document: Codable, Identifiable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var fileName: String

        public init(id: UUID = UUID(), name: String, fileName: String) {
            self.id = id
            self.name = name
            self.fileName = fileName
        }
    }

    /// Bandenspanning in bar.
    public var frontNormal: Double?
    public var rearNormal: Double?
    public var frontLoaded: Double?
    public var rearLoaded: Double?
    public var oil = ""
    public var tireSize = ""
    public var assistanceName = ""
    public var assistancePhone = ""
    public var insurer = ""
    public var policyNumber = ""
    public var documents: [Document] = []

    public init() {}

    /// Zet elk nieuw veld ook hier, en bij `filled(from:)`.
    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String { try values.decodeIfPresent(String.self, forKey: key) ?? "" }
        frontNormal = try values.decodeIfPresent(Double.self, forKey: .frontNormal)
        rearNormal = try values.decodeIfPresent(Double.self, forKey: .rearNormal)
        frontLoaded = try values.decodeIfPresent(Double.self, forKey: .frontLoaded)
        rearLoaded = try values.decodeIfPresent(Double.self, forKey: .rearLoaded)
        oil = try text(.oil)
        tireSize = try text(.tireSize)
        assistanceName = try text(.assistanceName)
        assistancePhone = try text(.assistancePhone)
        insurer = try text(.insurer)
        policyNumber = try text(.policyNumber)
        documents = try values.decodeIfPresent([Document].self, forKey: .documents) ?? []
    }

    /// Vult alleen wat hier leeg is.
    func filled(from other: Glovebox) -> Glovebox {
        var result = self
        func text(_ path: WritableKeyPath<Glovebox, String>) {
            if result[keyPath: path].isEmpty { result[keyPath: path] = other[keyPath: path] }
        }
        result.frontNormal = frontNormal ?? other.frontNormal
        result.rearNormal = rearNormal ?? other.rearNormal
        result.frontLoaded = frontLoaded ?? other.frontLoaded
        result.rearLoaded = rearLoaded ?? other.rearLoaded
        for path in [\Glovebox.oil, \.tireSize, \.assistanceName, \.assistancePhone, \.insurer, \.policyNumber] { text(path) }
        let ids = Set(documents.map(\.id))
        result.documents += other.documents.filter { !ids.contains($0.id) }
        return result
    }
}

/// De inhoud van `garage.json`.
public struct GarageData: Codable, Equatable, Sendable {
    public var entries: [MaintenanceEntry] = []
    public var expenses: [Expense] = []
    public var glovebox = Glovebox()

    public init(entries: [MaintenanceEntry] = [], expenses: [Expense] = [], glovebox: Glovebox = Glovebox()) {
        self.entries = entries
        self.expenses = expenses
        self.glovebox = glovebox
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        entries = try values.decodeIfPresent([MaintenanceEntry].self, forKey: .entries) ?? []
        expenses = try values.decodeIfPresent([Expense].self, forKey: .expenses) ?? []
        glovebox = try values.decodeIfPresent(Glovebox.self, forKey: .glovebox) ?? Glovebox()
    }

    public var isEmpty: Bool { self == GarageData() }

    public var attachmentNames: [String] { entries.flatMap(\.attachments) + glovebox.documents.map(\.fileName) }

    /// Voegt samen op id. Wat hier al staat, wordt nooit overschreven.
    public func merged(with other: GarageData) -> GarageData {
        let entryIDs = Set(entries.map(\.id)), expenseIDs = Set(expenses.map(\.id))
        return GarageData(entries: (entries + other.entries.filter { !entryIDs.contains($0.id) }).sorted { $0.date > $1.date },
                          expenses: (expenses + other.expenses.filter { !expenseIDs.contains($0.id) }).sorted { $0.date > $1.date },
                          glovebox: glovebox.filled(from: other.glovebox))
    }
}

/// Profieldiepte van de banden. 1,6 mm is wettelijk; 2 (zomer) en 4 mm (winter) is het gangbare advies.
public enum Tread {
    public enum Verdict: Equatable, Sendable { case illegal, replace, replaceWinter, fine }

    public static func verdict(_ depths: [Double]) -> Verdict? {
        guard let lowest = depths.min() else { return nil }
        if lowest < 1.6 { return .illegal }
        if lowest <= 2 { return .replace }
        return lowest <= 4 ? .replaceWinter : .fine
    }
}

// MARK: - Kosten

public enum CostCategory: String, CaseIterable, Sendable {
    case fuel, maintenance, fixed, road, parking, other

    public var label: String {
        switch self {
        case .fuel: "Brandstof"
        case .maintenance: "Onderhoud"
        case .fixed: "Verzekering en belasting"
        case .road: "Tol en vignet"
        case .parking: "Parkeren en wassen"
        case .other: "Overig"
        }
    }

    init(_ kind: Expense.Kind) {
        self = switch kind {
        case .insurance, .tax: .fixed
        case .toll, .vignette: .road
        case .parking, .wash: .parking
        case .other: .other
        }
    }
}

public struct CostBar: Identifiable, Equatable, Sendable {
    public var month: Date
    public var category: CostCategory
    public var amount: Double
    public var id: String { "\(month.timeIntervalSince1970)-\(category.rawValue)" }
}

/// Alleen wat je zelf hebt ingevuld, zonder afschrijving.
public struct CostSummary: Equatable, Sendable {
    /// Onder dit aantal kilometers zegt een bedrag per kilometer niets.
    public static let minimumKm = 100.0

    public var total = 0.0
    public var byCategory: [CostCategory: Double] = [:]
    public var bars: [CostBar] = []
    public var km = 0.0
    public var perKm: Double? { km >= Self.minimumKm ? total / km : nil }
    /// Van minstens één tankbeurt ontbreekt het bedrag.
    public var fuelIsIncomplete = false
}

public enum CarCosts {
    /// Kosten in een periode. Terugkerende uitgaven tellen per begonnen maand voor hun deel mee,
    /// en niets telt mee vanaf morgen. Met `fuelByCard` zijn tankbeurten niet jouw kosten.
    public static func summary(trips: [Trip], refuels: [Refuel], garage: GarageData, interval: DateInterval,
                               now: Date, calendar: Calendar, fuelByCard: Bool = false) -> CostSummary {
        var result = CostSummary()
        var amounts: [Date: [CostCategory: Double]] = [:]
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        func month(_ date: Date) -> Date { calendar.dateInterval(of: .month, for: date)?.start ?? date }
        func inside(_ date: Date) -> Bool { interval.start <= date && date < interval.end && date < tomorrow }
        func add(_ amount: Double, _ category: CostCategory, _ date: Date) {
            amounts[month(date), default: [:]][category, default: 0] += amount
        }

        for refuel in refuels where !fuelByCard && inside(refuel.date) {
            if let total = refuel.total { add(total, .fuel, refuel.date) } else { result.fuelIsIncomplete = true }
        }
        for entry in garage.entries where inside(entry.date) {
            if let cost = entry.cost { add(cost, .maintenance, entry.date) }
        }
        for expense in garage.expenses {
            guard let months = expense.repeats.months else {
                if inside(expense.date) { add(expense.amount, CostCategory(expense.kind), expense.date) }
                continue
            }
            let first = month(expense.date), last = expense.endDate.map(month)
            var current = month(interval.start)
            while current < interval.end && current < tomorrow {
                if current >= first, last.map({ current <= $0 }) ?? true {
                    add(expense.amount / Double(months), CostCategory(expense.kind), current)
                }
                guard let next = calendar.date(byAdding: .month, value: 1, to: current) else { break }
                current = next
            }
        }

        for (start, categories) in amounts.sorted(by: { $0.key < $1.key }) {
            for category in CostCategory.allCases {
                guard let amount = categories[category] else { continue }
                result.bars.append(CostBar(month: start, category: category, amount: amount))
                result.byCategory[category, default: 0] += amount
                result.total += amount
            }
        }
        result.km = trips.filter { interval.start <= $0.startedAt && $0.startedAt < interval.end }.reduce(0) { $0 + $1.distanceKm }
        return result
    }
}

// MARK: - Volgende beurt en herinneringen

public struct ServicePlan: Equatable, Sendable {
    public var km: Int?
    public var date: Date?

    public init(km: Int? = nil, date: Date? = nil) {
        self.km = km
        self.date = date
    }

    public init(car: Car) { self.init(km: car.serviceKm, date: car.serviceDate) }
}

/// De stand van iets wat verloopt. Altijd met tekst erbij tonen, niet alleen met kleur.
public enum DueStatus: Int, Comparable, Sendable {
    case good, soon, late

    public var label: String {
        switch self {
        case .good: "Goed"
        case .soon: "Binnenkort"
        case .late: "Te laat"
        }
    }

    public static func < (a: DueStatus, b: DueStatus) -> Bool { a.rawValue < b.rawValue }
}

public struct GarageReminder: Identifiable, Equatable, Sendable {
    public var id: String
    public var date: Date
    public var title: String
    public var body: String
}

public enum GarageReminders {
    public static let idPrefix = "garage-"
    public static let kmReminderID = idPrefix + "beurt-km"
    /// Alle id's die gepland kunnen zijn, om oude weg te halen.
    public static let allIDs = [idPrefix + "apk-60", idPrefix + "apk-30", idPrefix + "beurt-datum", kmReminderID]
    public static let kmMargin = 1500

    public static func days(until date: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    public static func inspectionStatus(_ due: Date, now: Date, calendar: Calendar) -> DueStatus {
        let left = days(until: due, now: now, calendar: calendar)
        return left < 0 ? .late : left <= 60 ? .soon : .good
    }

    /// Het dringendste van kilometers en datum. `nil` als er niets te beoordelen is.
    public static func serviceStatus(_ plan: ServicePlan, odometer: Int?, now: Date, calendar: Calendar) -> DueStatus? {
        var statuses: [DueStatus] = []
        if let km = plan.km, let odometer {
            statuses.append(km < odometer ? .late : km - odometer <= kmMargin ? .soon : .good)
        }
        if let date = plan.date {
            let left = days(until: date, now: now, calendar: calendar)
            statuses.append(left < 0 ? .late : left <= 30 ? .soon : .good)
        }
        return statuses.max()
    }

    /// Wat er nog gepland moet worden, steeds om 10:00 en nooit in het verleden.
    /// `kmPlanned` is het moment dat eerder voor deze kilometerstand is gekozen: die melding komt maar één keer.
    public static func upcoming(car: Car, odometer: Int?, kmPlanned: Date? = nil, now: Date, calendar: Calendar) -> [GarageReminder] {
        var result: [GarageReminder] = []
        func atTen(_ date: Date) -> Date? { calendar.date(bySettingHour: 10, minute: 0, second: 0, of: date) }
        func plan(_ id: String, _ due: Date, daysBefore: Int, _ title: String, _ body: String) {
            guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: due), let time = atTen(day), time > now else { return }
            result.append(GarageReminder(id: idPrefix + id, date: time, title: title, body: body))
        }
        if let due = car.inspectionDue {
            let day = Dutch.day(due, timeZone: calendar.timeZone)
            for before in [60, 30] {
                plan("apk-\(before)", due, daysBefore: before, "APK over \(before) dagen", "Je APK is geldig tot \(day). Maak een afspraak.")
            }
        }
        if let date = car.serviceDate {
            plan("beurt-datum", date, daysBefore: 30, "Onderhoud over 30 dagen",
                 "De volgende beurt is op \(Dutch.day(date, timeZone: calendar.timeZone)).")
        }
        if let km = car.serviceKm, let odometer, km - odometer <= kmMargin {
            let today = atTen(now).flatMap { $0 > now ? $0 : nil }
            let next = today ?? calendar.date(byAdding: .day, value: 1, to: now).flatMap(atTen)
            if let time = kmPlanned ?? next, time > now {
                result.append(GarageReminder(id: kmReminderID, date: time, title: "Onderhoud komt eraan",
                                             body: "De volgende beurt is bij \(Dutch.number(Double(km))) km. Maak een afspraak."))
            }
        }
        return result
    }
}
