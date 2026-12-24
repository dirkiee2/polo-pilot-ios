import Foundation

public enum StatsPeriod: String, CaseIterable, Sendable {
    case week, month, year, all

    public var label: String {
        switch self {
        case .week: "Week"
        case .month: "Maand"
        case .year: "Jaar"
        case .all: "Alles"
        }
    }

    /// Stap van de staven in de grafiek.
    public var step: Calendar.Component {
        switch self {
        case .week, .month: .day
        case .year: .month
        case .all: .year
        }
    }

    /// `offset` 0 is de huidige periode, -1 de vorige. Voor alles is er geen grens.
    public func interval(offset: Int = 0, now: Date, calendar: Calendar) -> DateInterval? {
        guard self != .all else { return nil }
        // Een week begint op maandag, wat de instelling van de telefoon ook is.
        var calendar = calendar
        calendar.firstWeekday = 2
        let unit: Calendar.Component = self == .week ? .weekOfYear : self == .month ? .month : .year
        // Eerst naar het begin van de periode: vanaf 31 maart een maand terug is anders geen februari.
        guard let start = calendar.dateInterval(of: unit, for: now)?.start,
              let shifted = calendar.date(byAdding: unit, value: offset, to: start) else { return nil }
        return calendar.dateInterval(of: unit, for: shifted)
    }
}

public struct DistanceBar: Identifiable, Equatable, Sendable {
    public var start: Date
    public var purpose: TripPurpose
    public var km: Double
    public var id: String { "\(start.timeIntervalSince1970)-\(purpose.rawValue)" }
}

/// Totalen over een periode. Een rit telt mee in de periode waarin hij begon.
public struct Statistics: Equatable, Sendable {
    public var tripCount = 0
    public var km = 0.0
    public var businessKm = 0.0
    public var personalKm: Double { km - businessKm }
    public var drivingSeconds: TimeInterval = 0
    public var longestKm = 0.0
    public var refuelCount = 0
    public var liters = 0.0
    public var paid = 0.0
    /// Van minstens één tankbeurt ontbreekt het bedrag.
    public var paidIsIncomplete = false
    public var consumption: Double?
    public var costPerKm: Double?
    public var bars: [DistanceBar] = []

    /// Gemiddelde over de rijtijd, zonder pauzes.
    public var averageSpeed: Double? { drivingSeconds >= 60 ? km / (drivingSeconds / 3600) : nil }

    public init(trips: [Trip], refuels: [Refuel], interval: DateInterval?, step: Calendar.Component, calendar: Calendar) {
        func inside(_ date: Date) -> Bool { interval.map { $0.start <= date && date < $0.end } ?? true }
        var totals: [Date: [TripPurpose: Double]] = [:]
        for trip in trips where inside(trip.startedAt) {
            let distance = trip.distanceKm
            tripCount += 1
            km += distance
            businessKm += trip.businessKm
            if let end = trip.endedAt { drivingSeconds += trip.drivingSeconds(at: end) }
            longestKm = max(longestKm, distance)
            let start = calendar.dateInterval(of: step, for: trip.startedAt)?.start ?? trip.startedAt
            totals[start, default: [:]][trip.purpose, default: 0] += distance
        }
        bars = totals.sorted { $0.key < $1.key }.flatMap { start, byPurpose in
            TripPurpose.allCases.compactMap { purpose in
                byPurpose[purpose].map { DistanceBar(start: start, purpose: purpose, km: $0) }
            }
        }
        for refuel in refuels where inside(refuel.date) {
            refuelCount += 1
            liters += refuel.liters
            if let total = refuel.total { paid += total } else { paidIsIncomplete = true }
        }
        // Eerst over alle tankbeurten rekenen: de vorige volle tank ligt vaak in een eerdere maand.
        let periods = FuelLog.consumption(refuels).filter { inside($0.date) }
        consumption = FuelLog.average(periods)
        costPerKm = FuelLog.costPerKm(periods)
    }
}
