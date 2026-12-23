import Foundation

public enum BackupError: Error, Equatable {
    case newerVersion(Int)
    case unreadable
}

/// Alles van de app in één bestand. De lopende rit hoort er niet in.
public struct Backup: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var createdAt: Date
    public var trips: [Trip]
    public var refuels: [Refuel]
    public var car: Car?
    /// UUID van de rit naar de tekst van het routebestand.
    public var routes: [String: String]
    public var photo: Data?
    /// Ontbreekt in back-ups van voor de vaste plekken.
    public var places: [KnownPlace]?
    /// Onderhoud, uitgaven en handschoenenkastje. Ontbreekt in oudere back-ups.
    public var garage: GarageData?
    /// Bijlagen uit de garage, van bestandsnaam naar inhoud.
    public var documents: [String: Data]?
    /// Ontbreekt in back-ups van voor de reizen.
    public var journeys: [Journey]?

    public init(createdAt: Date, trips: [Trip], refuels: [Refuel], car: Car?, routes: [String: String], photo: Data?,
                places: [KnownPlace]? = nil, garage: GarageData? = nil, documents: [String: Data]? = nil,
                journeys: [Journey]? = nil) {
        version = Self.currentVersion
        self.createdAt = createdAt
        self.trips = trips
        self.refuels = refuels
        self.car = car
        self.routes = routes
        self.photo = photo
        self.places = places
        self.garage = garage
        self.documents = documents
        self.journeys = journeys
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    public static func decode(_ data: Data) throws -> Backup {
        // Eerst alleen de versie. Anders lijkt een bestand van een nieuwere app kapot.
        struct Header: Decodable { var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { throw BackupError.unreadable }
        guard header.version <= currentVersion else { throw BackupError.newerVersion(header.version) }
        guard let backup = try? JSONDecoder().decode(Backup.self, from: data) else { throw BackupError.unreadable }
        return backup
    }

    public static func fileName(at date: Date, timeZone: TimeZone) -> String {
        "PoloPilot-\(Dutch.format(date, "yyyy-MM-dd", timeZone)).json"
    }
}
