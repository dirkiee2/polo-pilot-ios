import Foundation

/// Hoogte langs de afgelegde weg. De hoogte van GPS schommelt, dus alles hier is een schatting.
public struct ElevationProfile: Equatable, Sendable {
    public struct Sample: Equatable, Sendable, Identifiable {
        public var id: Int
        public var km: Double
        public var meters: Double
        /// Alleen punten uit hetzelfde stuk worden met een lijn verbonden.
        public var segment: Int
    }

    /// Kleinere hoogteverschillen zijn niet van GPS-ruis te onderscheiden.
    static let threshold = 10.0

    public var samples: [Sample] = []
    /// Geschatte stijg- en daalmeters. `nil` als de hoogte onbekend is.
    public var climb: Double?
    public var descent: Double?
    /// Van een deel van de punten ontbreekt de hoogte.
    public var isPartial = false

    /// `routes` in de volgorde waarin ze gereden zijn. `limit` begrenst het aantal punten in de grafiek.
    public init(routes: [Route], limit: Int = 300) {
        var meters = 0.0, up = 0.0, down = 0.0
        var all: [Sample] = []
        var segment = 0, missing = 0
        for part in routes.flatMap(\.segments) {
            segment += 1
            var reference: Double?
            var previous: GeoSample?
            for point in part {
                let here = GeoSample(time: point.time, latitude: point.latitude, longitude: point.longitude, accuracy: 0, speed: nil)
                if let previous { meters += previous.meters(to: here) }
                previous = here
                guard let altitude = point.altitude else {
                    missing += 1
                    continue
                }
                all.append(Sample(id: all.count, km: meters / 1000, meters: altitude, segment: segment))
                guard let base = reference else {
                    reference = altitude
                    continue
                }
                if altitude - base >= Self.threshold {
                    up += altitude - base
                    reference = altitude
                } else if base - altitude >= Self.threshold {
                    down += base - altitude
                    reference = altitude
                }
            }
        }
        guard all.count >= 2 else { return }
        climb = up
        descent = down
        isPartial = missing > 0
        samples = Self.thinned(all, limit: limit)
    }

    /// Per vak het laagste en hoogste punt, zodat toppen en dalen zichtbaar blijven.
    private static func thinned(_ all: [Sample], limit: Int) -> [Sample] {
        guard all.count > limit, limit >= 2 else { return all }
        let buckets = limit / 2
        return (0..<buckets).flatMap { bucket -> [Sample] in
            let slice = all[(bucket * all.count / buckets)..<((bucket + 1) * all.count / buckets)]
            guard let low = slice.min(by: { $0.meters < $1.meters }), let high = slice.max(by: { $0.meters < $1.meters }) else { return [] }
            return low.id == high.id ? [low] : [low, high].sorted { $0.id < $1.id }
        }
    }
}
