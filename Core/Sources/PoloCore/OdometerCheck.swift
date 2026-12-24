import Foundation

/// Iets in de kilometerstanden dat niet sluit.
public struct OdometerIssue: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        /// Kilometers die in geen enkele rit staan.
        case gap(km: Int)
        /// De volgende rit begint lager dan waar de vorige ophield.
        case overlap(km: Int)
        /// Eindstand lager dan de beginstand van dezelfde rit.
        case decreasing
    }

    public var kind: Kind
    /// Bij `.decreasing` zijn `fromTripID` en `toTripID` dezelfde rit.
    public var fromTripID: UUID
    public var toTripID: UUID
    /// Einde van de laatste rit vóór het probleem en begin van de rit erna. Bij `.decreasing` begin en einde van de rit.
    public var fromDate: Date
    public var toDate: Date
    public var fromOdometer: Int
    public var toOdometer: Int

    public var id: String { "\(fromTripID.uuidString)-\(toTripID.uuidString)-\(toOdometer)-\(kind == .decreasing ? "stand" : "tussen")" }
}

public enum OdometerCheck {
    /// Nieuwste eerst. Ritten zonder standen ertussen tellen mee met hun GPS-afstand.
    /// Standen van tankbeurten en metingen (`car`) kunnen ook een gat laten zien.
    /// Standen vanaf `activeSince` horen bij de lopende rit, die nog niet in `trips` staat.
    public static func issues(trips: [Trip], refuels: [Refuel] = [], car: Car? = nil, activeSince: Date? = nil) -> [OdometerIssue] {
        let sorted = trips.filter { $0.endedAt != nil }.sorted { $0.startedAt < $1.startedAt }
        guard let first = sorted.first?.startedAt else { return [] }
        var others = CarEstimate.readings(trips: [], refuels: refuels, car: car).filter { reading in
            reading.date >= first && reading.date < activeSince ?? .distantFuture
                && !sorted.contains { $0.startedAt < reading.date && reading.date < $0.endedAt ?? $0.startedAt }
        }.sorted { $0.date < $1.date }[...]

        var result: [OdometerIssue] = []
        var last: (km: Int, tripID: UUID)?
        var lastTripID: UUID?
        var lastEnd = Date.distantPast
        var between = 0.0

        /// Vergelijkt een stand met de vorige, na `meters` aan ritten zonder stand. Geeft terug of er iets niet klopt.
        @discardableResult
        func compare(_ km: Int, after meters: Double, at date: Date, tripID: UUID, gapsOnly: Bool, startKm: Int? = nil) -> Bool {
            guard let last else { return false }
            let driven = meters / 1000
            let difference = Double(km - last.km) - driven
            let tolerance = max(2, driven * 0.03)
            let off = Int(abs(difference).rounded())
            var kind: OdometerIssue.Kind?
            if difference >= tolerance {
                kind = .gap(km: off)
            } else if !gapsOnly, difference <= -tolerance || (meters == 0 && difference < 0) {
                // Zonder ritten ertussen kan een teller nooit teruglopen.
                kind = .overlap(km: off)
            }
            guard let kind else { return false }
            result.append(OdometerIssue(kind: kind, fromTripID: last.tripID, toTripID: tripID, fromDate: lastEnd,
                                        toDate: date, fromOdometer: last.km, toOdometer: startKm ?? km))
            return true
        }

        /// De stand van een tankbeurt of meting telt alleen als hij een gat laat zien, of als er nog niets is.
        func check(before date: Date, upcoming: ArraySlice<Trip>) {
            while let reading = others.first, reading.date <= date {
                others.removeFirst()
                // Hoger dan de eerstvolgende rit: eerder een typefout dan een gat.
                if let next = upcoming.lazy.compactMap({ $0.startOdometer ?? $0.endOdometer }).first, reading.km > next { continue }
                guard let tripID = upcoming.first?.id ?? lastTripID else { continue }
                if last != nil, !compare(reading.km, after: between, at: reading.date, tripID: tripID, gapsOnly: true) { continue }
                last = (reading.km, lastTripID ?? tripID)
                between = 0
                lastEnd = reading.date
            }
        }

        for (index, trip) in sorted.enumerated() {
            guard let endedAt = trip.endedAt else { continue }
            check(before: trip.startedAt, upcoming: sorted[index...])
            if let start = trip.startOdometer {
                compare(start, after: between, at: trip.startedAt, tripID: trip.id, gapsOnly: false)
            } else if let end = trip.endOdometer {
                // Alleen een eindstand: het gat zit vóór deze rit, dus reken zijn eigen afstand eraf.
                compare(end, after: between + trip.distanceKm * 1000, at: trip.startedAt, tripID: trip.id, gapsOnly: true,
                        startKm: end - Int(trip.distanceKm.rounded()))
            }
            var end = trip.endOdometer
            if let start = trip.startOdometer, let stop = end, stop < start {
                result.append(OdometerIssue(kind: .decreasing, fromTripID: trip.id, toTripID: trip.id, fromDate: trip.startedAt,
                                            toDate: endedAt, fromOdometer: start, toOdometer: stop))
                // Niet op de foute stand verder rekenen.
                end = nil
            }
            if let end {
                last = (end, trip.id)
                between = 0
            } else if let start = trip.startOdometer {
                last = (start, trip.id)
                between = trip.gpsMeters
            } else {
                between += trip.distanceKm * 1000
            }
            lastTripID = trip.id
            lastEnd = endedAt
        }
        check(before: .distantFuture, upcoming: [])
        return result.reversed()
    }

    /// Voorstel voor de ontbrekende kilometers, alleen bij een gat. De gebruiker controleert het zelf.
    public static func fill(_ issue: OdometerIssue) -> Trip? {
        guard case .gap(let km) = issue.kind, issue.fromDate <= issue.toDate else { return nil }
        // Vanaf de eindstand terugrekenen: ritten zonder standen ertussen tellen dan niet dubbel.
        var trip = Trip(startedAt: issue.fromDate, startOdometer: issue.toOdometer - km)
        // De echte rijtijd is onbekend. Met 60 km/u blijven rijtijd en gemiddelde redelijk, ook als er weken tussen zitten.
        trip.endedAt = min(issue.toDate, issue.fromDate.addingTimeInterval(Double(km) * 60))
        trip.endOdometer = issue.toOdometer
        trip.note = "Aangevuld uit kilometerstanden"
        return trip
    }
}
