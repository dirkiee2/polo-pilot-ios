import Foundation

/// Zoeken en filteren in de rittenlijst.
public struct TripFilter: Equatable, Sendable {
    public enum Period: String, CaseIterable, Sendable {
        case all, month, year, lastYear, custom

        public var label: String {
            switch self {
            case .all: "Alles"
            case .month: "Deze maand"
            case .year: "Dit jaar"
            case .lastYear: "Vorig jaar"
            case .custom: "Zelf kiezen"
            }
        }

        /// `from` en `to` tellen alleen bij `.custom`, met beide dagen helemaal erin. `nil` bij alles.
        public func interval(from: Date, to: Date, now: Date, calendar: Calendar) -> DateInterval? {
            switch self {
            case .all:
                return nil
            case .month:
                return calendar.dateInterval(of: .month, for: now)
            case .year:
                return calendar.dateInterval(of: .year, for: now)
            case .lastYear:
                return calendar.date(byAdding: .year, value: -1, to: now).flatMap { calendar.dateInterval(of: .year, for: $0) }
            case .custom:
                let start = calendar.startOfDay(for: min(from, to)), last = calendar.startOfDay(for: max(from, to))
                return calendar.date(byAdding: .day, value: 1, to: last).map { DateInterval(start: start, end: $0) }
            }
        }
    }

    public var query = ""
    public var purpose: TripPurpose?
    public var period = Period.all
    public var from: Date
    public var to: Date
    public var journeyID: UUID?

    public init(now: Date = Date()) {
        from = now.addingTimeInterval(-30 * 86_400)
        to = now
    }

    public var isActive: Bool { !words.isEmpty || purpose != nil || period != .all || journeyID != nil }

    /// Elk woord moet ergens voorkomen: in een adres, de naam van een vaste plek, de notitie of de afwijkende route.
    public func apply(to trips: [Trip], places: [KnownPlace], journeys: [Journey], now: Date, calendar: Calendar) -> [Trip] {
        let words = words
        let interval = period.interval(from: from, to: to, now: now, calendar: calendar)
        let members = journeyID.map { id in Set(journeys.first { $0.id == id }?.tripIDs ?? []) }
        return trips.filter { trip in
            if let purpose, trip.purpose != purpose { return false }
            if let interval, !(interval.start <= trip.startedAt && trip.startedAt < interval.end) { return false }
            if let members, !members.contains(trip.id) { return false }
            guard !words.isEmpty else { return true }
            var texts = [trip.note, trip.deviatingRoute ?? ""]
            for place in [trip.start, trip.end] {
                texts.append(place?.address ?? "")
                texts.append(PlaceRules.match(place, in: places)?.name ?? "")
            }
            let haystack = Self.folded(texts.joined(separator: "\n"))
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    private var words: [String] { Self.folded(query).split(whereSeparator: \.isWhitespace).map(String.init) }

    /// Hoofdletters en accenten tellen niet mee.
    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "nl_NL"))
    }
}
