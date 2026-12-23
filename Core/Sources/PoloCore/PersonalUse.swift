import Foundation

/// Privékilometers met een auto van de zaak in één kalenderjaar. Met een Verklaring geen privégebruik
/// mag je er hooguit 500 rijden, anders volgt bijtelling. Heb je de auto maar een deel van het jaar,
/// dan is de grens naar verhouding lager (Belastingdienst: 3 van de 12 maanden is 125 km).
public struct PersonalUse: Equatable, Sendable {
    public static let fullYearKm = 500.0

    /// De grens voor dit jaar.
    public private(set) var limitKm = Self.fullYearKm
    /// Waarschuwen vanaf 80%, dus bij een heel jaar vanaf 400 km.
    public var warningKm: Double { limitKm * 0.8 }

    public var km = 0.0
    /// Afgeronde ritten van dit jaar waarvan de soort nog niet is nagekeken.
    public var needsReview = 0

    /// Een rit telt in het jaar waarin hij begon, net als in het belastingrapport.
    public init(trips: [Trip], active: Trip? = nil, year: Int, car: Car = Car(), calendar: Calendar) {
        func inYear(_ trip: Trip) -> Bool { calendar.component(.year, from: trip.startedAt) == year }
        let finished = trips.filter(inYear)
        km = (finished + [active].compactMap { $0 }.filter(inYear)).reduce(0) { $0 + $1.personalKm }
        needsReview = finished.filter(\.needsReview).count
        limitKm = Self.limit(year: year, from: car.availableFrom, until: car.availableUntil, calendar: calendar)
    }

    /// Telt de maanden waarin je de auto hebt, een halve maand voor de helft. Valt het jaar er helemaal buiten,
    /// dan kloppen de datums niet met de ritten en geldt de gewone grens.
    static func limit(year: Int, from: Date?, until: Date?, calendar: Calendar) -> Double {
        let first = from.map(calendar.startOfDay) ?? .distantPast
        // De laatste dag telt nog mee.
        let end = until.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) } ?? .distantFuture
        let months = (1...12).reduce(0.0) { sum, number in
            guard let start = calendar.date(from: DateComponents(year: year, month: number)),
                  let month = calendar.dateInterval(of: .month, for: start), max(first, month.start) < min(end, month.end) else { return sum }
            let days = calendar.dateComponents([.day], from: max(first, month.start), to: min(end, month.end)).day ?? 0
            let all = calendar.dateComponents([.day], from: month.start, to: month.end).day ?? 30
            return sum + Double(days) / Double(all)
        }
        return months > 0 ? (months / 12 * fullYearKm + 0.001).rounded(.down) : fullYearKm
    }

    /// Hele kilometers, naar boven: 500,4 km is al meer dan 500. Eerst op honderden meters, tegen rekenruis.
    public var wholeKm: Double { ((km * 10).rounded() / 10).rounded(.up) }

    /// Precies op de grens mag nog.
    public var status: DueStatus { wholeKm > limitKm ? .late : wholeKm >= warningKm ? .soon : .good }

    public var statusText: String {
        switch status {
        case .good: "Ruim binnen de grens"
        case .soon: wholeKm < limitKm ? "Bijna op de grens" : "Op de grens"
        case .late: "Boven de grens"
        }
    }

    public var text: String { "\(Dutch.number(wholeKm)) van \(Dutch.number(limitKm)) km" }

    /// Het jaartal als de periode precies een kalenderjaar is, anders `nil`.
    public static func wholeYear(_ interval: DateInterval, calendar: Calendar) -> Int? {
        calendar.dateInterval(of: .year, for: interval.start) == interval ? calendar.component(.year, from: interval.start) : nil
    }
}
