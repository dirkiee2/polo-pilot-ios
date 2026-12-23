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
    public var isOpen: Bool
    public var product: String

    public init(id: String, name: String, address: String, latitude: Double, longitude: Double, distanceKm: Double,
                price: Double?, isOpen: Bool, product: String) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.distanceKm = distanceKm
        self.price = price
        self.isOpen = isOpen
        self.product = product
    }
}

public enum FuelError: Error, Equatable, Sendable {
    case refused(String)
}

public enum FuelSource: String, CaseIterable, Codable, Sendable {
    case austria, germany

    public var credit: String {
        switch self {
        case .austria: "Oostenrijk: E-Control Spritpreisrechner"
        case .germany: "Duitsland: Tankerkönig, MTS-K (CC BY 4.0)"
        }
    }

    /// Ruime rechthoeken. In het grensgebied worden beide bronnen bevraagd.
    public static func covering(latitude: Double, longitude: Double) -> [FuelSource] {
        var result: [FuelSource] = []
        if (46.3...49.1).contains(latitude), (9.5...17.2).contains(longitude) { result.append(.austria) }
        if (47.2...55.1).contains(latitude), (5.8...15.1).contains(longitude) { result.append(.germany) }
        return result
    }

    public func url(latitude: Double, longitude: Double, grade: FuelGrade, key: String?) -> URL? {
        // Twee decimalen is ongeveer een kilometer. Preciezer hoeft de prijsdienst je plek niet te weten.
        let lat = Self.rounded(latitude), lon = Self.rounded(longitude)
        switch self {
        case .austria:
            return URL(string: "https://api.e-control.at/sprit/1.0/search/gas-stations/by-address?latitude=\(lat)&longitude=\(lon)&fuelType=SUP&includeClosed=false")
        case .germany:
            guard let key, UUID(uuidString: key) != nil else { return nil }
            return URL(string: "https://creativecommons.tankerkoenig.de/json/list.php?lat=\(lat)&lng=\(lon)&rad=15&sort=price&type=\(grade.rawValue)&apikey=\(key)")
        }
    }

    public func decode(_ data: Data, grade: FuelGrade) throws -> [FuelStation] {
        switch self {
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

    /// Alleen open stations met een geldige prijs, goedkoopste eerst.
    public static func ranked(_ stations: [FuelStation]) -> [FuelStation] {
        stations.filter { $0.isOpen && ($0.price ?? 0) > 0.5 }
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
