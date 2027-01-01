import Foundation

public enum TripPurpose: String, Codable, CaseIterable, Sendable {
    case personal, business

    public var label: String { self == .personal ? "Privé" : "Zakelijk" }
}

public struct Place: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var address: String?

    public init(latitude: Double, longitude: Double, address: String? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.address = address
    }

    /// Een zelf ingetypt adres krijgt de coördinaten 0,0 en heeft dus geen echte plek.
    public var hasLocation: Bool { latitude != 0 || longitude != 0 }
}

public struct Break: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    /// Achteraf herkend aan stilstand, niet door de bestuurder ingedrukt.
    public var automatic: Bool

    public init(start: Date, end: Date, automatic: Bool = false) {
        self.start = start
        self.end = end
        self.automatic = automatic
    }

    public var seconds: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// Een rit zoals die in de rittenregistratie komt. De route staat in een apart bestand.
public struct Trip: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var purpose: TripPurpose
    public var startedAt: Date
    public var endedAt: Date?
    public var startOdometer: Int?
    public var endOdometer: Int?
    public var start: Place?
    public var end: Place?
    public var gpsMeters: Double
    /// De GPS viel onderweg langer uit. Dat stuk is hemelsbreed geteld.
    public var hasGap: Bool
    public var breaks: [Break]
    /// Liter per 100 km volgens de boordcomputer.
    public var consumption: Double?
    public var pricePerLiter: Double?
    public var note: String
    /// Achteraf zelf ingevoerd. De afstand zonder kilometerstanden komt dan niet uit GPS.
    public var isManual: Bool
    /// Vanzelf begonnen of afgerond: de soort is nog niet door de bestuurder bevestigd.
    public var needsReview: Bool
    /// Alleen als de gereden route afweek van de gebruikelijke, voor de rittenregistratie.
    public var deviatingRoute: String?
    /// Kilometers die privé zijn omgereden tijdens een zakelijke rit.
    public var privateDetourKm: Double?
    /// `true`: de opname stopte tijdens het rijden. Waar en wanneer de rit eindigde, is onbekend.
    public var endMissing: Bool?
    /// Wanneer welke afstand was gereden, als paren achter elkaar: seconden sinds `startedAt` en GPS-meters.
    /// De laatste stap is de laatste beweging. Leeg bij oude en zelf ingevoerde ritten, en na aanpassen.
    public var progress: [Int]?

    public init(id: UUID = UUID(), purpose: TripPurpose = .personal, startedAt: Date, startOdometer: Int? = nil) {
        self.id = id
        self.purpose = purpose
        self.startedAt = startedAt
        self.startOdometer = startOdometer
        gpsMeters = 0
        hasGap = false
        breaks = []
        note = ""
        isManual = false
        needsReview = false
    }

    /// Alleen velden met een vanzelfsprekende standaardwaarde mogen ontbreken.
    /// Zet elk nieuw veld ook hier, anders wordt het niet gelezen.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        purpose = try values.decodeIfPresent(TripPurpose.self, forKey: .purpose) ?? .personal
        startedAt = try values.decode(Date.self, forKey: .startedAt)
        endedAt = try values.decodeIfPresent(Date.self, forKey: .endedAt)
        startOdometer = try values.decodeIfPresent(Int.self, forKey: .startOdometer)
        endOdometer = try values.decodeIfPresent(Int.self, forKey: .endOdometer)
        start = try values.decodeIfPresent(Place.self, forKey: .start)
        end = try values.decodeIfPresent(Place.self, forKey: .end)
        gpsMeters = try values.decode(Double.self, forKey: .gpsMeters)
        hasGap = try values.decodeIfPresent(Bool.self, forKey: .hasGap) ?? false
        breaks = try values.decodeIfPresent([Break].self, forKey: .breaks) ?? []
        consumption = try values.decodeIfPresent(Double.self, forKey: .consumption)
        pricePerLiter = try values.decodeIfPresent(Double.self, forKey: .pricePerLiter)
        note = try values.decodeIfPresent(String.self, forKey: .note) ?? ""
        isManual = try values.decodeIfPresent(Bool.self, forKey: .isManual) ?? false
        needsReview = try values.decodeIfPresent(Bool.self, forKey: .needsReview) ?? false
        deviatingRoute = try values.decodeIfPresent(String.self, forKey: .deviatingRoute)
        privateDetourKm = try values.decodeIfPresent(Double.self, forKey: .privateDetourKm)
        endMissing = try values.decodeIfPresent(Bool.self, forKey: .endMissing)
        progress = try values.decodeIfPresent([Int].self, forKey: .progress)
    }

    public var odometerKm: Int? {
        guard let startOdometer, let endOdometer, endOdometer >= startOdometer else { return nil }
        return endOdometer - startOdometer
    }

    /// De kilometerteller gaat voor. Zonder beide standen geldt de GPS-meting.
    public var distanceKm: Double { odometerKm.map(Double.init) ?? gpsMeters / 1000 }

    /// Zakelijke kilometers, zonder de privé omgereden kilometers.
    public var businessKm: Double { purpose == .business ? max(0, distanceKm - max(0, privateDetourKm ?? 0)) : 0 }
    public var personalKm: Double { distanceKm - businessKm }

    public var liters: Double? { consumption.map { distanceKm * $0 / 100 } }

    public var fuelCost: Double? {
        guard let liters, let pricePerLiter else { return nil }
        return liters * pricePerLiter
    }

    /// Welk deel van de afstand na zoveel seconden was gereden. `nil` zonder bruikbare stappen.
    func distanceShare(after seconds: Double) -> Double? {
        guard let progress, progress.count.isMultiple(of: 2), let total = progress.last, total > 0 else { return nil }
        var from = (seconds: 0.0, meters: 0.0)
        for index in stride(from: 0, to: progress.count, by: 2) {
            let to = (seconds: Double(progress[index]), meters: Double(progress[index + 1]))
            if seconds < to.seconds {
                let part = (seconds - from.seconds) / (to.seconds - from.seconds)
                return (from.meters + (to.meters - from.meters) * part) / Double(total)
            }
            from = to
        }
        return 1
    }

    public var breakSeconds: TimeInterval { breaks.reduce(0) { $0 + $1.seconds } }

    public func drivingSeconds(at now: Date) -> TimeInterval {
        max(0, (endedAt ?? now).timeIntervalSince(startedAt) - breakSeconds)
    }
}
