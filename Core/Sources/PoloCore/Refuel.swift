import Foundation

/// Een tankbeurt, zoals op de bon.
public struct Refuel: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var date: Date
    public var liters: Double
    /// Betaald bedrag in euro.
    public var total: Double?
    public var odometer: Int?
    public var isFull: Bool
    /// Tussen de vorige genoteerde tankbeurt en deze is er getankt zonder het te noteren.
    public var missedPrevious: Bool
    public var station: String
    public var place: Place?

    public init(id: UUID = UUID(), date: Date, liters: Double, total: Double? = nil, odometer: Int? = nil,
                isFull: Bool = true, missedPrevious: Bool = false, station: String = "", place: Place? = nil) {
        self.id = id
        self.date = date
        self.liters = liters
        self.total = total
        self.odometer = odometer
        self.isFull = isFull
        self.missedPrevious = missedPrevious
        self.station = station
        self.place = place
    }

    /// Alleen velden met een vanzelfsprekende standaardwaarde mogen ontbreken.
    /// Zet elk nieuw veld ook hier, anders wordt het niet gelezen.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        date = try values.decode(Date.self, forKey: .date)
        liters = try values.decode(Double.self, forKey: .liters)
        total = try values.decodeIfPresent(Double.self, forKey: .total)
        odometer = try values.decodeIfPresent(Int.self, forKey: .odometer)
        isFull = try values.decodeIfPresent(Bool.self, forKey: .isFull) ?? true
        missedPrevious = try values.decodeIfPresent(Bool.self, forKey: .missedPrevious) ?? false
        station = try values.decodeIfPresent(String.self, forKey: .station) ?? ""
        place = try values.decodeIfPresent(Place.self, forKey: .place)
    }

    public var pricePerLiter: Double? {
        guard let total, liters > 0 else { return nil }
        return total / liters
    }
}

/// Echt verbruik tussen twee volle tanks.
public struct Consumption: Identifiable, Equatable, Sendable {
    /// De tankbeurt waarmee de tank weer vol was.
    public var id: UUID
    public var date: Date
    public var km: Double
    public var liters: Double
    /// `nil` als van een tankbeurt het bedrag ontbreekt.
    public var cost: Double?

    public var per100: Double { liters / km * 100 }
}

public enum FuelLog {
    /// Buiten deze grenzen (liter per 100 km) klopt een kilometerstand of hoeveelheid niet.
    static let plausible = 2.0...30.0

    /// Van volle tank tot volle tank. Halve tankbeurten daartussen tellen mee.
    /// Zonder kilometerstand, na een gemiste tankbeurt of bij een typefout is het verbruik onbekend, en wordt er niets geraden.
    public static func consumption(_ refuels: [Refuel]) -> [Consumption] {
        var result: [Consumption] = []
        var fullAt: Int?
        var liters = 0.0
        var cost: Double? = 0
        for refuel in refuels.sorted(by: { $0.date < $1.date }) {
            if refuel.missedPrevious { fullAt = nil }
            liters += refuel.liters
            cost = cost.flatMap { sum in refuel.total.map { sum + $0 } }
            guard refuel.isFull, let odometer = refuel.odometer else { continue }
            if let fullAt, odometer > fullAt, plausible.contains(liters / Double(odometer - fullAt) * 100) {
                result.append(Consumption(id: refuel.id, date: refuel.date, km: Double(odometer - fullAt), liters: liters, cost: cost))
            }
            fullAt = odometer
            liters = 0
            cost = 0
        }
        return result
    }

    /// Gewogen gemiddelde in liter per 100 km.
    public static func average(_ periods: [Consumption]) -> Double? {
        let km = periods.reduce(0) { $0 + $1.km }
        return km > 0 ? periods.reduce(0) { $0 + $1.liters } / km * 100 : nil
    }

    /// Brandstofkosten per kilometer, alleen over stukken waarvan alle bedragen bekend zijn.
    public static func costPerKm(_ periods: [Consumption]) -> Double? {
        let known = periods.filter { $0.cost != nil }
        let km = known.reduce(0) { $0 + $1.km }
        return km > 0 ? known.reduce(0) { $0 + ($1.cost ?? 0) } / km : nil
    }
}
