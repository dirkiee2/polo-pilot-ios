import Foundation

/// Een plek met een eigen naam, zoals thuis of werk.
public struct KnownPlace: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case home, work, other

        public var label: String {
            switch self {
            case .home: "Thuis"
            case .work: "Werk"
            case .other: "Anders"
            }
        }
    }

    public static let defaultRadius = 150.0

    public var id: UUID
    public var name: String
    public var latitude: Double
    public var longitude: Double
    /// In meters.
    public var radius: Double
    public var kind: Kind

    public init(id: UUID = UUID(), name: String, latitude: Double, longitude: Double,
                radius: Double = KnownPlace.defaultRadius, kind: Kind = .other) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
        self.kind = kind
    }

    /// Zonder positie is het geen plek. De rest heeft een vanzelfsprekende standaardwaarde.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        latitude = try values.decode(Double.self, forKey: .latitude)
        longitude = try values.decode(Double.self, forKey: .longitude)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        radius = try values.decodeIfPresent(Double.self, forKey: .radius) ?? Self.defaultRadius
        kind = try values.decodeIfPresent(Kind.self, forKey: .kind) ?? .other
    }

    public var place: Place { Place(latitude: latitude, longitude: longitude) }
}

/// Herkent vaste plekken en stelt daarmee de soort rit voor.
public enum PlaceRules {
    /// Aankomsten dichter bij elkaar dan dit zijn dezelfde plek.
    static let clusterMeters = 150.0
    static let suggestionCount = 3

    /// De dichtstbijzijnde vaste plek waarvan de straal dit punt bevat.
    public static func match(_ place: Place?, in known: [KnownPlace]) -> KnownPlace? {
        guard let place, place.hasLocation else { return nil }
        return known.filter(\.place.hasLocation)
            .map { (known: $0, meters: meters(place, $0.place)) }
            .filter { $0.meters <= $0.known.radius }
            .min { $0.meters < $1.meters }?.known
    }

    /// De naam van de vaste plek, anders het adres. `nil` als beide ontbreken.
    public static func label(_ place: Place?, in known: [KnownPlace]) -> String? {
        match(place, in: known)?.name ?? place?.address
    }

    /// Eerst de laatste eigen keuze op dit traject, heen of terug. Anders is woon-werk zakelijk,
    /// want zo telt het in de rittenregistratie van een auto van de zaak.
    public static func suggestedPurpose(for trip: Trip, places: [KnownPlace], history: [Trip]) -> TripPurpose? {
        guard let from = match(trip.start, in: places), let to = match(trip.end, in: places), from.id != to.id else { return nil }
        let pair: Set = [from.id, to.id]
        let last = history
            .filter { other in
                guard other.id != trip.id, !other.needsReview,
                      let start = match(other.start, in: places), let end = match(other.end, in: places) else { return false }
                return start.id != end.id && pair == [start.id, end.id]
            }
            .max { $0.startedAt < $1.startedAt }
        if let last { return last.purpose }
        return [from.kind, to.kind].contains(.home) && [from.kind, to.kind].contains(.work) ? .business : nil
    }

    /// Aankomstplekken zonder naam waar je minstens drie keer was, vaakst eerst.
    public static func suggestions(trips: [Trip], known: [KnownPlace]) -> [Place] {
        var groups: [(place: Place, count: Int)] = []
        for trip in trips.sorted(by: { $0.startedAt > $1.startedAt }) {
            guard trip.endedAt != nil, let end = trip.end, end.hasLocation, match(end, in: known) == nil else { continue }
            if let index = groups.firstIndex(where: { meters($0.place, end) <= clusterMeters }) {
                groups[index].count += 1
                if groups[index].place.address == nil { groups[index].place.address = end.address }
            } else {
                groups.append((end, 1))
            }
        }
        // Bij gelijke aantallen eerst de plek van de nieuwste rit.
        return groups.enumerated()
            .filter { $0.element.count >= suggestionCount }
            .sorted { $0.element.count == $1.element.count ? $0.offset < $1.offset : $0.element.count > $1.element.count }
            .map(\.element.place)
    }

    private static func meters(_ a: Place, _ b: Place) -> Double {
        func sample(_ place: Place) -> GeoSample {
            GeoSample(time: .distantPast, latitude: place.latitude, longitude: place.longitude, accuracy: 0, speed: nil)
        }
        return sample(a).meters(to: sample(b))
    }
}
