import Foundation

/// Een reis bundelt ritten. Tankbeurten en uitgaven in die periode horen er vanzelf bij, tot je ze uitzet.
public struct Journey: Codable, Identifiable, Equatable, Sendable {
    /// Zoveel dagen voor vertrek stelt de app ook uitgaven voor, zoals een vignet. Die staan eerst uit.
    static let daysBefore = 14
    /// Alleen uitgaven die bij onderweg zijn horen.
    public static let expenseKinds: [Expense.Kind] = [.toll, .vignette, .parking]

    public var id: UUID
    public var name: String
    /// Een id zonder rit blijft staan: komt de rit terug uit een back-up, dan hoort hij er weer bij.
    public var tripIDs: [UUID]
    /// Tankbeurten en uitgaven die buiten de periode vallen maar er toch bij horen.
    public var addedCosts: [UUID]
    /// Tankbeurten en uitgaven die in de periode vallen maar er niet bij horen.
    public var excludedCosts: [UUID]

    public init(id: UUID = UUID(), name: String, tripIDs: [UUID] = [], addedCosts: [UUID] = [], excludedCosts: [UUID] = []) {
        self.id = id
        self.name = name
        self.tripIDs = tripIDs
        self.addedCosts = addedCosts
        self.excludedCosts = excludedCosts
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        tripIDs = try values.decodeIfPresent([UUID].self, forKey: .tripIDs) ?? []
        addedCosts = try values.decodeIfPresent([UUID].self, forKey: .addedCosts) ?? []
        excludedCosts = try values.decodeIfPresent([UUID].self, forKey: .excludedCosts) ?? []
    }

    /// Na samenvoegen of splitsen: hoorde een van de oude ritten erbij, dan `new` ook.
    /// Er gaat nooit een id weg, dus ook een half gelukte wijziging kost de reis geen rit.
    public mutating func include(_ new: UUID, ifContains old: [UUID]) {
        if !tripIDs.contains(new), tripIDs.contains(where: old.contains) { tripIDs.append(new) }
    }

    /// De ritten van deze reis, oudste eerst.
    public func trips(in all: [Trip]) -> [Trip] {
        let ids = Set(tripIDs)
        return all.filter { ids.contains($0.id) }.sorted { $0.startedAt < $1.startedAt }
    }

    /// Van de eerste dag tot en met de laatste dag. `nil` zonder ritten.
    public func period(trips all: [Trip], calendar: Calendar) -> DateInterval? {
        let own = trips(in: all)
        guard let first = own.first, let last = own.map({ $0.endedAt ?? $0.startedAt }).max(),
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else { return nil }
        return DateInterval(start: calendar.startOfDay(for: first.startedAt), end: end)
    }

    public func includes(_ id: UUID, date: Date, period: DateInterval?) -> Bool {
        if addedCosts.contains(id) { return true }
        guard let period, period.start <= date, date < period.end else { return false }
        return !excludedCosts.contains(id)
    }

    /// Wat je kunt aan- of uitzetten: de periode, de twee weken ervoor en wat je al had toegevoegd.
    public func offers(_ id: UUID, date: Date, period: DateInterval?, calendar: Calendar) -> Bool {
        if addedCosts.contains(id) { return true }
        guard let period, let from = calendar.date(byAdding: .day, value: -Self.daysBefore, to: period.start) else { return false }
        return from <= date && date < period.end
    }

    public mutating func set(_ id: UUID, date: Date, included: Bool, period: DateInterval?) {
        addedCosts.removeAll { $0 == id }
        excludedCosts.removeAll { $0 == id }
        let isInside = period.map { $0.start <= date && date < $0.end } ?? false
        if included, !isInside { addedCosts.append(id) }
        if !included, isInside { excludedCosts.append(id) }
    }
}

/// De cijfers van een reis. Alleen ingevulde bedragen tellen; wat ontbreekt wordt gemeld.
public struct JourneySummary: Equatable, Sendable {
    public var trips: [Trip]
    public var refuels: [Refuel]
    public var expenses: [Expense]
    public var km = 0.0
    public var drivingSeconds: TimeInterval = 0
    public var fuelPaid = 0.0
    public var refuelsWithoutAmount = 0
    public var expenseTotal = 0.0
    /// Met een tankpas staat het getankte bedrag buiten het totaal.
    public var fuelByCard = false
    public var total: Double { (fuelByCard ? 0 : fuelPaid) + expenseTotal }

    public init(_ journey: Journey, trips all: [Trip], refuels: [Refuel], expenses: [Expense], calendar: Calendar,
                fuelByCard: Bool = false) {
        self.fuelByCard = fuelByCard
        let period = journey.period(trips: all, calendar: calendar)
        trips = journey.trips(in: all)
        self.refuels = refuels.filter { journey.includes($0.id, date: $0.date, period: period) }.sorted { $0.date < $1.date }
        self.expenses = expenses.filter {
            $0.repeats == .none && Journey.expenseKinds.contains($0.kind) && journey.includes($0.id, date: $0.date, period: period)
        }.sorted { $0.date < $1.date }
        for trip in trips {
            km += trip.distanceKm
            drivingSeconds += trip.drivingSeconds(at: trip.endedAt ?? trip.startedAt)
        }
        for refuel in self.refuels {
            if let paid = refuel.total { fuelPaid += paid } else { refuelsWithoutAmount += 1 }
        }
        expenseTotal = self.expenses.reduce(0) { $0 + $1.amount }
    }
}
