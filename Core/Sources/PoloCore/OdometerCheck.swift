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

    public var id: String { "\(fromTripID.uuidString)-\(toTripID.uuidString)-\(kind == .decreasing ? "stand" : "tussen")" }
}

public enum OdometerCheck {
    /// Nieuwste eerst. Ritten zonder standen ertussen tellen mee met hun GPS-afstand.
    public static func issues(trips: [Trip]) -> [OdometerIssue] {
        var result: [OdometerIssue] = []
        var last: (km: Int, tripID: UUID)?
        var lastEnd = Date.distantPast
        var between = 0.0
        for trip in trips.sorted(by: { $0.startedAt < $1.startedAt }) {
            guard let endedAt = trip.endedAt else { continue }
            if let start = trip.startOdometer, let last {
                let driven = between / 1000
                let difference = Double(start - last.km) - driven
                let tolerance = max(2, driven * 0.03)
                let km = Int(abs(difference).rounded())
                var kind: OdometerIssue.Kind?
                if difference >= tolerance {
                    kind = .gap(km: km)
                } else if difference <= -tolerance || (between == 0 && difference < 0) {
                    // Zonder ritten ertussen kan een teller nooit teruglopen.
                    kind = .overlap(km: km)
                }
                if let kind {
                    result.append(OdometerIssue(kind: kind, fromTripID: last.tripID, toTripID: trip.id, fromDate: lastEnd,
                                                toDate: trip.startedAt, fromOdometer: last.km, toOdometer: start))
                }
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
            lastEnd = endedAt
        }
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
