import Foundation

/// Welke adressen nog ontbreken, in welke volgorde en wanneer er opnieuw gevraagd mag worden.
public enum AddressRules {
    /// Binnen deze afstand is het dezelfde plek en is er geen nieuwe aanvraag nodig.
    static let reuseMeters = 50.0

    public enum Target: Hashable, Sendable {
        case tripStart(UUID), tripEnd(UUID), refuel(UUID)
    }

    public struct Missing: Equatable, Sendable {
        public var target: Target
        public var place: Place
        public var date: Date
    }

    /// Nieuwste eerst. Wat eerder mislukte, komt achteraan, zodat één lastige plek de rest niet tegenhoudt.
    public static func missing(trips: [Trip], refuels: [Refuel], failed: Set<Target> = []) -> [Missing] {
        var result: [Missing] = []
        func add(_ target: Target, _ place: Place?, _ date: Date) {
            guard let place, place.address == nil, place.hasLocation else { return }
            result.append(Missing(target: target, place: place, date: date))
        }
        for trip in trips {
            add(.tripStart(trip.id), trip.start, trip.startedAt)
            add(.tripEnd(trip.id), trip.end, trip.endedAt ?? trip.startedAt)
        }
        for refuel in refuels { add(.refuel(refuel.id), refuel.place, refuel.date) }
        return result.sorted {
            let first = failed.contains($0.target), second = failed.contains($1.target)
            return first == second ? $0.date > $1.date : second
        }
    }

    /// Het adres van de dichtstbijzijnde bekende plek binnen 50 meter.
    public static func known(near place: Place, trips: [Trip], refuels: [Refuel]) -> String? {
        guard place.hasLocation else { return nil }
        var best: (meters: Double, address: String)?
        for other in trips.flatMap({ [$0.start, $0.end] }) + refuels.map(\.place) {
            guard let other, other.hasLocation, let address = other.address, !address.isEmpty else { continue }
            let meters = sample(place).meters(to: sample(other))
            if meters <= reuseMeters, meters < best?.meters ?? .infinity { best = (meters, address) }
        }
        return best?.address
    }

    private static func sample(_ place: Place) -> GeoSample {
        GeoSample(time: .distantPast, latitude: place.latitude, longitude: place.longitude, accuracy: 0, speed: nil)
    }
}

/// Rust na een fout: eerst 5 minuten, daarna steeds het dubbele tot een uur.
public struct AddressBackoff: Equatable, Sendable {
    private var wait: TimeInterval = 0
    private var until = Date.distantPast

    public init() {}

    public func allows(_ now: Date) -> Bool { now >= until }

    public mutating func failed(at now: Date) {
        wait = wait == 0 ? 5 * 60 : min(wait * 2, 60 * 60)
        until = now.addingTimeInterval(wait)
    }

    public mutating func succeeded() { wait = 0 }
}
