import Foundation

public enum LicensePlate {
    public static func normalized(_ text: String) -> String {
        String(text.uppercased().unicodeScalars.filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }.map(Character.init))
    }

    public static func isValid(_ text: String) -> Bool { normalized(text).count == 6 }

    /// Zet streepjes waar letters en cijfers wisselen, en halverwege een reeks van vier.
    public static func formatted(_ text: String) -> String {
        let plate = normalized(text)
        guard plate.count == 6 else { return plate }
        var groups: [String] = []
        for character in plate {
            if let last = groups.last?.last, last.isNumber == character.isNumber {
                groups[groups.count - 1].append(character)
            } else {
                groups.append(String(character))
            }
        }
        return groups.flatMap { $0.count == 4 ? [String($0.prefix(2)), String($0.suffix(2))] : [$0] }.joined(separator: "-")
    }
}

/// De auto. Staat alleen op de iPhone; het kenteken hoort niet in de broncode.
public struct Car: Codable, Equatable, Sendable {
    public var name = "Mijn Polo"
    public var plate = ""
    public var tankLiters = 40.0
    public var inspectionDue: Date?
    public var hasRecall = false
    public var serviceKm: Int?

    public init() {}

    /// Ontbrekende velden krijgen de standaardwaarde, zodat een ouder bestand leesbaar blijft.
    /// Zet elk nieuw veld ook hier, anders wordt het niet gelezen.
    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? name
        plate = try values.decodeIfPresent(String.self, forKey: .plate) ?? plate
        tankLiters = try values.decodeIfPresent(Double.self, forKey: .tankLiters) ?? tankLiters
        inspectionDue = try values.decodeIfPresent(Date.self, forKey: .inspectionDue)
        hasRecall = try values.decodeIfPresent(Bool.self, forKey: .hasRecall) ?? hasRecall
        serviceKm = try values.decodeIfPresent(Int.self, forKey: .serviceKm)
    }
}

/// Openbare voertuiggegevens van de RDW.
public struct VehicleRecord: Equatable, Sendable {
    public var model: String
    public var color: String?
    public var inspectionDue: Date?
    public var hasRecall: Bool

    public static func url(plate: String) -> URL? {
        guard LicensePlate.isValid(plate) else { return nil }
        return URL(string: "https://opendata.rdw.nl/resource/m9d7-ebf2.json?kenteken=\(LicensePlate.normalized(plate))")
    }

    /// `nil` als de RDW dit kenteken niet kent.
    public static func decode(_ data: Data) throws -> VehicleRecord? {
        try JSONDecoder().decode([Row].self, from: data).first.map { row in
            let words = [row.merk, row.handelsbenaming].compactMap { $0?.capitalized }
            return VehicleRecord(model: words.joined(separator: " "), color: row.eerste_kleur?.lowercased(),
                                 inspectionDue: row.vervaldatum_apk.flatMap(date), hasRecall: row.openstaande_terugroepactie_indicator == "Ja")
        }
    }

    private struct Row: Decodable {
        var merk: String?, handelsbenaming: String?, eerste_kleur: String?, vervaldatum_apk: String?
        var openstaande_terugroepactie_indicator: String?
    }

    /// Midden op de dag, zodat de datum in elke tijdzone hier dezelfde blijft.
    private static func date(_ text: String) -> Date? {
        guard text.count == 8, let number = Int(text) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current
        return calendar.date(from: DateComponents(year: number / 10_000, month: number / 100 % 100, day: number % 100, hour: 12))
    }
}

/// Wat er naar schatting op de teller en in de tank zit. Het dashboard van de auto blijft leidend.
public enum CarEstimate {
    /// De laatst ingevulde stand plus alles wat daarna is gereden.
    public static func odometer(trips: [Trip], refuels: [Refuel], active: Trip? = nil, now: Date) -> Int? {
        let all = trips + (active.map { [$0] } ?? [])
        var readings: [(date: Date, km: Int)] = refuels.compactMap { refuel in refuel.odometer.map { (refuel.date, $0) } }
        for trip in all {
            if let start = trip.startOdometer { readings.append((trip.startedAt, start)) }
            if let end = trip.endOdometer, let date = trip.endedAt { readings.append((date, end)) }
        }
        guard let last = readings.max(by: { $0.date < $1.date }) else { return nil }
        let since = all.reduce(0.0) { sum, trip in
            let end = trip.endedAt ?? now
            guard end > last.date else { return sum }
            // Is er halverwege een rit getankt, dan telt het deel van de rit daarna, naar verhouding van de tijd.
            let length = end.timeIntervalSince(trip.startedAt)
            let part = length > 0 ? min(1, end.timeIntervalSince(max(last.date, trip.startedAt)) / length) : 1
            return sum + trip.distanceKm * part
        }
        return last.km + Int(since.rounded())
    }

    public struct Fuel: Equatable, Sendable {
        public var liters: Double
        /// Tussen 0 en 1.
        public var level: Double
        public var rangeKm: Double
    }

    /// Rekent vanaf de laatste volle tank met kilometerstand, met je eigen gemiddelde verbruik.
    public static func fuel(refuels: [Refuel], odometer: Int?, tankLiters: Double) -> Fuel? {
        let sorted = refuels.sorted { $0.date < $1.date }
        guard let odometer, tankLiters > 0, let average = FuelLog.average(FuelLog.consumption(refuels)),
              let index = sorted.lastIndex(where: { $0.isFull && $0.odometer != nil }), let full = sorted[index].odometer,
              odometer >= full, !sorted[(index + 1)...].contains(where: \.missedPrevious) else { return nil }
        let added = sorted[(index + 1)...].reduce(0) { $0 + $1.liters }
        let liters = min(tankLiters, max(0, tankLiters + added - Double(odometer - full) * average / 100))
        return Fuel(liters: liters, level: liters / tankLiters, rangeKm: liters / average * 100)
    }

    /// Onderweg: van het bereik op het dashboard terug naar liters. `nil` zolang je verbruik onbekend is.
    public static func fuel(rangeKm: Double, refuels: [Refuel], tankLiters: Double) -> Fuel? {
        guard tankLiters > 0, let average = FuelLog.average(FuelLog.consumption(refuels)) else { return nil }
        let liters = min(tankLiters, max(0, rangeKm) * average / 100)
        return Fuel(liters: liters, level: liters / tankLiters, rangeKm: max(0, rangeKm))
    }

    /// Wat er nog in de tank past. Is dat onbekend of minder dan 5 liter, dan geldt een gewone tankbeurt van 30 liter.
    public static func litersToFill(fuel: Fuel?, tankLiters: Double) -> Double {
        guard let fuel, tankLiters - fuel.liters >= 5 else { return 30 }
        return tankLiters - fuel.liters
    }
}

public extension Statistics {
    /// Kilometers van de laatste maanden, ook de maanden zonder rit.
    static func recentMonths(_ trips: [Trip], count: Int, now: Date, calendar: Calendar) -> [(start: Date, km: Double)] {
        (0..<count).reversed().compactMap { back in
            StatsPeriod.month.interval(offset: -back, now: now, calendar: calendar).map { month in
                (month.start, trips.filter { month.start <= $0.startedAt && $0.startedAt < month.end }.reduce(0) { $0 + $1.distanceKm })
            }
        }
    }
}
