import Foundation

public enum FuelGrade: String, Codable, CaseIterable, Sendable {
    case e10, e5

    public var label: String { self == .e10 ? "Euro 95 (E10)" : "Super 95 (E5)" }
}

public struct FuelStation: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var address: String
    public var latitude: Double
    public var longitude: Double
    /// Hemelsbreed. Over de weg kan het veel verder zijn.
    public var distanceKm: Double
    public var price: Double?
    /// `nil` als de bron dat niet vertelt (Frankrijk en Italië).
    public var isOpen: Bool?
    public var product: String
    /// Wanneer het station deze prijs doorgaf. `nil` als de bron dat niet vertelt.
    public var updatedAt: Date?

    public init(id: String, name: String, address: String, latitude: Double, longitude: Double, distanceKm: Double,
                price: Double?, isOpen: Bool?, product: String, updatedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.distanceKm = distanceKm
        self.price = price
        self.isOpen = isOpen
        self.product = product
        self.updatedAt = updatedAt
    }
}

public enum FuelError: Error, Equatable, Sendable {
    case refused(String)
    case missingKey
    case unreadable
}

public enum FuelSource: String, CaseIterable, Codable, Sendable {
    case austria, germany, france, italy

    public static let radiusKm = 15.0

    public var credit: String {
        switch self {
        case .austria: "Oostenrijk: E-Control Spritpreisrechner"
        case .germany: "Duitsland: Tankerkönig, MTS-K (CC BY 4.0)"
        case .france: "Frankrijk: Prix des carburants, DGCCRF (Licence Ouverte 2.0)"
        case .italy: "Italië: MIMIT, Osservatorio carburanti (IODL 2.0)"
        }
    }

    var adjective: String {
        switch self {
        case .austria: "Oostenrijkse"
        case .germany: "Duitse"
        case .france: "Franse"
        case .italy: "Italiaanse"
        }
    }

    /// Grove rechthoeken per land: breedte en daarna lengte.
    private var areas: [(ClosedRange<Double>, ClosedRange<Double>)] {
        switch self {
        case .austria: [(46.3...49.1, 9.5...17.2)]
        case .germany: [(47.2...55.1, 5.8...15.1)]
        case .france: [
            (43.3...49.5, -1.8...6.0), (42.4...43.3, -1.8...3.2), (47.2...48.9, -4.8 ... -1.8),
            (49.5...51.1, 1.5...3.2), (49.5...50.2, -1.9...1.5), (49.5...50.2, 3.2...4.9),
            (47.4...49.2, 6.0...7.6), (48.3...49.05, 7.4...8.2),
            (46.1...47.4, 6.0...6.8), (44.1...46.1, 6.0...7.0), (43.1...44.1, 6.0...7.6), (41.3...43.05, 8.5...9.6),
        ]
        case .italy: [
            (44.0...45.9, 6.8...13.0), (43.8...44.1, 7.5...10.0), (45.8...46.4, 8.0...10.6), (46.0...47.1, 10.4...12.4),
            (45.5...46.6, 12.3...13.8), (41.8...44.5, 9.9...14.0), (39.8...42.0, 13.0...18.5), (37.9...40.2, 15.6...17.2),
            (36.6...38.3, 12.3...15.7), (38.8...41.3, 8.1...9.9),
        ]
        }
    }

    /// Alle bronnen waarvan het land het zoekgebied raakt. In een grensgebied zijn dat er meer.
    public static func covering(latitude: Double, longitude: Double) -> [FuelSource] {
        // Oostenrijk en Duitsland zijn al ruim genomen. Bij de andere telt de zoekstraal erbij.
        let north = radiusKm / 111, east = north / max(0.2, cos(latitude * .pi / 180))
        return allCases.filter { source in
            let margin = source == .france || source == .italy
            return source.areas.contains { latitudes, longitudes in
                latitude >= latitudes.lowerBound - (margin ? north : 0) && latitude <= latitudes.upperBound + (margin ? north : 0)
                    && longitude >= longitudes.lowerBound - (margin ? east : 0) && longitude <= longitudes.upperBound + (margin ? east : 0)
            }
        }
    }

    /// De bestanden die samen het antwoord vormen. Leeg als de sleutel ontbreekt.
    public func urls(latitude: Double, longitude: Double, grade: FuelGrade, key: String?) -> [URL] {
        // Twee decimalen is ongeveer een kilometer. Preciezer hoeft de prijsdienst je plek niet te weten.
        let lat = Self.rounded(latitude), lon = Self.rounded(longitude)
        switch self {
        case .austria:
            return [URL(string: "https://api.e-control.at/sprit/1.0/search/gas-stations/by-address?latitude=\(lat)&longitude=\(lon)&fuelType=SUP&includeClosed=false")].compactMap { $0 }
        case .germany:
            guard let key, UUID(uuidString: key) != nil else { return [] }
            return [URL(string: "https://creativecommons.tankerkoenig.de/json/list.php?lat=\(lat)&lng=\(lon)&rad=15&sort=price&type=\(grade.rawValue)&apikey=\(key)")].compactMap { $0 }
        case .france:
            return [FrenchFuel.url(latitude: lat, longitude: lon, grade: grade)].compactMap { $0 }
        case .italy:
            // Landelijke bestanden: er gaat geen plek mee.
            return ItalianFuel.urls
        }
    }

    /// `parts` zijn de antwoorden in dezelfde volgorde als `urls`. De plek blijft op het toestel en dient voor de afstand.
    public func decode(_ parts: [Data], grade: FuelGrade, latitude: Double = 0, longitude: Double = 0, now: Date = Date()) throws -> [FuelStation] {
        guard let data = parts.first else { throw FuelError.unreadable }
        switch self {
        case .france:
            return try FrenchFuel.stations(data, grade: grade, latitude: latitude, longitude: longitude, now: now)
        case .italy:
            guard parts.count == 2 else { throw FuelError.unreadable }
            return try ItalianFuel.stations(registry: data, prices: parts[1], latitude: latitude, longitude: longitude, now: now)
        case .austria:
            return try JSONDecoder().decode([Austrian].self, from: data).map { item in
                let price = item.prices?.first { $0.fuelType == "SUP" }
                return FuelStation(
                    id: "at-\(item.id)", name: item.name,
                    address: [item.location.address, item.location.city].compactMap { $0 }.joined(separator: ", "),
                    latitude: item.location.latitude, longitude: item.location.longitude,
                    distanceKm: item.distance ?? 0, price: price?.amount, isOpen: item.open ?? false, product: "Super 95"
                )
            }
        case .germany:
            let reply = try JSONDecoder().decode(German.self, from: data)
            guard reply.ok else { throw FuelError.refused(reply.message ?? "Onbekende fout") }
            return (reply.stations ?? []).map { item in
                let brand = item.brand?.trimmingCharacters(in: .whitespaces) ?? ""
                let street = [item.street, item.houseNumber].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                return FuelStation(
                    id: "de-\(item.id)", name: brand.isEmpty ? item.name : brand,
                    address: street.filter { !$0.isEmpty }.joined(separator: " ") + ", " + item.place,
                    latitude: item.lat, longitude: item.lng, distanceKm: item.dist,
                    price: item.price, isOpen: item.isOpen, product: grade.label
                )
            }
        }
    }

    /// Stations met een geldige prijs die niet dicht zijn, goedkoopste eerst.
    public static func ranked(_ stations: [FuelStation]) -> [FuelStation] {
        stations.filter { $0.isOpen != false && ($0.price ?? 0) > 0.5 }
            .sorted { ($0.price ?? 0, $0.distanceKm) < ($1.price ?? 0, $1.distanceKm) }
    }

    private static func rounded(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

private struct Austrian: Decodable {
    struct Location: Decodable { var address: String?; var city: String?; var latitude: Double; var longitude: Double }
    struct Price: Decodable { var fuelType: String; var amount: Double }
    var id: Int
    var name: String
    var location: Location
    var distance: Double?
    var open: Bool?
    var prices: [Price]?
}

private struct German: Decodable {
    struct Station: Decodable {
        var id: String, name: String, place: String
        var brand: String?, street: String?, houseNumber: String?
        var lat: Double, lng: Double, dist: Double
        var price: Double?
        var isOpen: Bool
    }
    var ok: Bool
    var message: String?
    var stations: [Station]?
}
