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
    /// De volgende beurt op datum, naast of in plaats van kilometers.
    public var serviceDate: Date?
    /// Fabrieksopgave van de RDW (WLTP, l/100 km), met het kenteken waarvoor die geldt.
    public var factoryConsumption: Double?
    public var factoryPlate: String?
    /// Voor de rittenregistratie. Leeg: merk en type komen van de RDW, als die bekend zijn.
    public var brand: String?
    public var model: String?
    /// Periode waarin je over de auto beschikt.
    public var availableFrom: Date?
    public var availableUntil: Date?
    /// Eigen tarief per zakelijke kilometer in euro.
    public var kmRate: Double?
    /// Kilometerstand die je uit het portaal van Volkswagen hebt overgenomen, met het meetmoment.
    public var odometerReading: Int?
    public var odometerReadAt: Date?
    public var isCompanyCar = false
    /// Alleen bij een auto van de zaak: bewaak de 500 km privé per jaar.
    public var tracksPersonalLimit = false
    /// Alleen bij een auto van de zaak: brandstof gaat via een tankpas.
    public var hasFuelCard = false
    /// Tankinhoud (procent) en actieradius uit het portaal, met het meetmoment.
    public var portalFuelPercent: Int?
    public var portalRangeKm: Int?
    public var portalFuelReadAt: Date?

    public init() {}

    public var watchesPersonalLimit: Bool { isCompanyCar && tracksPersonalLimit }
    /// Brandstof is dan niet jouw kostenpost.
    public var paysFuelByCard: Bool { isCompanyCar && hasFuelCard }

    /// De fabrieksopgave, maar alleen zolang het kenteken niet is gewijzigd.
    public var factory: Double? { factoryPlate == LicensePlate.normalized(plate) ? factoryConsumption : nil }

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
        serviceDate = try values.decodeIfPresent(Date.self, forKey: .serviceDate)
        factoryConsumption = try values.decodeIfPresent(Double.self, forKey: .factoryConsumption)
        factoryPlate = try values.decodeIfPresent(String.self, forKey: .factoryPlate)
        brand = try values.decodeIfPresent(String.self, forKey: .brand)
        model = try values.decodeIfPresent(String.self, forKey: .model)
        availableFrom = try values.decodeIfPresent(Date.self, forKey: .availableFrom)
        availableUntil = try values.decodeIfPresent(Date.self, forKey: .availableUntil)
        kmRate = try values.decodeIfPresent(Double.self, forKey: .kmRate)
        odometerReading = try values.decodeIfPresent(Int.self, forKey: .odometerReading)
        odometerReadAt = try values.decodeIfPresent(Date.self, forKey: .odometerReadAt)
        isCompanyCar = try values.decodeIfPresent(Bool.self, forKey: .isCompanyCar) ?? isCompanyCar
        tracksPersonalLimit = try values.decodeIfPresent(Bool.self, forKey: .tracksPersonalLimit) ?? tracksPersonalLimit
        hasFuelCard = try values.decodeIfPresent(Bool.self, forKey: .hasFuelCard) ?? hasFuelCard
        portalFuelPercent = try values.decodeIfPresent(Int.self, forKey: .portalFuelPercent)
        portalRangeKm = try values.decodeIfPresent(Int.self, forKey: .portalRangeKm)
        portalFuelReadAt = try values.decodeIfPresent(Date.self, forKey: .portalFuelReadAt)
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
                                 inspectionDue: RDW.date(row.vervaldatum_apk), hasRecall: row.openstaande_terugroepactie_indicator == "Ja")
        }
    }

    private struct Row: Decodable {
        var merk: String?, handelsbenaming: String?, eerste_kleur: String?, vervaldatum_apk: String?
        var openstaande_terugroepactie_indicator: String?
    }
}

/// Wat er naar schatting op de teller en in de tank zit. Het dashboard van de auto blijft leidend.
public enum CarEstimate {
    /// De laatst genoteerde stand, zonder wat daarna is gereden.
    public static func lastReading(trips: [Trip], refuels: [Refuel], car: Car? = nil) -> (date: Date, km: Int)? {
        var readings: [(date: Date, km: Int)] = refuels.compactMap { refuel in refuel.odometer.map { (refuel.date, $0) } }
        if let km = car?.odometerReading, let date = car?.odometerReadAt { readings.append((date, km)) }
        for trip in trips {
            if let start = trip.startOdometer { readings.append((trip.startedAt, start)) }
            if let end = trip.endOdometer, let date = trip.endedAt { readings.append((date, end)) }
        }
        return readings.max { $0.date < $1.date }
    }

    /// De laatst ingevulde stand plus alles wat daarna is gereden.
    public static func odometer(trips: [Trip], refuels: [Refuel], active: Trip? = nil, car: Car? = nil, now: Date) -> Int? {
        let all = trips + (active.map { [$0] } ?? [])
        guard let last = lastReading(trips: all, refuels: refuels, car: car) else { return nil }
        return last.km + Int(driven(since: last.date, trips: all, now: now).rounded())
    }

    /// Kilometers die na dit moment zijn gereden. De lopende rit moet al in `trips` staan.
    static func driven(since date: Date, trips: [Trip], now: Date) -> Double {
        trips.reduce(0.0) { sum, trip in
            let end = trip.endedAt ?? now
            guard end > date else { return sum }
            // Valt het moment halverwege een rit, dan telt het deel van de rit daarna, naar verhouding van de tijd.
            let length = end.timeIntervalSince(trip.startedAt)
            let part = length > 0 ? min(1, end.timeIntervalSince(max(date, trip.startedAt)) / length) : 1
            return sum + trip.distanceKm * part
        }
    }

    public struct Fuel: Equatable, Sendable {
        public var liters: Double
        /// Tussen 0 en 1.
        public var level: Double
        public var rangeKm: Double
        /// Gerekend met de fabrieksopgave, omdat er nog geen eigen verbruik is.
        public var isFactory = false
        /// Alleen bij een meting uit het portaal: wanneer, en wat er sindsdien is gereden.
        public var measuredAt: Date?
        public var drivenKm: Double?
    }

    /// Rekent vanaf de laatste volle tank met kilometerstand, met je eigen gemiddelde verbruik.
    /// Zonder eigen verbruik uit volle tanken geldt de fabrieksopgave als startschatting.
    public static func fuel(refuels: [Refuel], odometer: Int?, tankLiters: Double, factory: Double? = nil) -> Fuel? {
        let sorted = refuels.sorted { $0.date < $1.date }
        let own = FuelLog.average(FuelLog.consumption(refuels))
        guard let odometer, tankLiters > 0, let average = own ?? factory, average > 0,
              let index = sorted.lastIndex(where: { $0.isFull && $0.odometer != nil }), let full = sorted[index].odometer,
              odometer >= full, !sorted[(index + 1)...].contains(where: \.missedPrevious) else { return nil }
        let added = sorted[(index + 1)...].reduce(0) { $0 + $1.liters }
        let liters = min(tankLiters, max(0, tankLiters + added - Double(odometer - full) * average / 100))
        return Fuel(liters: liters, level: liters / tankLiters, rangeKm: liters / average * 100, isFactory: own == nil)
    }

    /// Onderweg: van het bereik op het dashboard terug naar liters. `nil` zolang je verbruik onbekend is.
    public static func fuel(rangeKm: Double, refuels: [Refuel], tankLiters: Double, factory: Double? = nil) -> Fuel? {
        let own = FuelLog.average(FuelLog.consumption(refuels))
        guard tankLiters > 0, let average = own ?? factory, average > 0 else { return nil }
        let liters = min(tankLiters, max(0, rangeKm) * average / 100)
        return Fuel(liters: liters, level: liters / tankLiters, rangeKm: max(0, rangeKm), isFactory: own == nil)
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
