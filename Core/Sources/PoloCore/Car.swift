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
    /// Vroegere schakelaar voor een tankpas. Wordt niet meer gebruikt, maar blijft bewaard.
    public var hasFuelCard = false
    /// Tankinhoud (procent) en actieradius uit het portaal, met het meetmoment.
    public var portalFuelPercent: Int?
    public var portalRangeKm: Int?
    public var portalFuelReadAt: Date?
    /// Tank of actieradius hierboven tikte je zelf over van het dashboard. Anders komt de meting van Volkswagen.
    public var fuelFromDashboard: Bool?

    public init() {}

    public var watchesPersonalLimit: Bool { isCompanyCar && tracksPersonalLimit }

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
        fuelFromDashboard = try values.decodeIfPresent(Bool.self, forKey: .fuelFromDashboard)
    }
}

/// Wat er naar schatting op de teller en in de tank zit. Het dashboard van de auto blijft leidend.
public enum CarEstimate {
    /// De laatst genoteerde stand, zonder wat daarna is gereden.
    public static func lastReading(trips: [Trip], refuels: [Refuel], car: Car? = nil) -> (date: Date, km: Int)? {
        readings(trips: trips, refuels: refuels, car: car).max { $0.date < $1.date }
    }

    /// Alle echt genoteerde of gemeten kilometerstanden. Nooit een schatting.
    static func readings(trips: [Trip], refuels: [Refuel], car: Car?) -> [(date: Date, km: Int)] {
        var readings: [(date: Date, km: Int)] = refuels.compactMap { refuel in refuel.odometer.map { (refuel.date, $0) } }
        if let km = car?.odometerReading, let date = car?.odometerReadAt { readings.append((date, km)) }
        for trip in trips {
            if let start = trip.startOdometer { readings.append((trip.startedAt, start)) }
            if let end = trip.endOdometer, let date = trip.endedAt { readings.append((date, end)) }
        }
        return readings
    }

    /// De laatst ingevulde stand plus alles wat daarna is gereden.
    public static func odometer(trips: [Trip], refuels: [Refuel], active: Trip? = nil, car: Car? = nil, now: Date) -> Int? {
        let all = trips + (active.map { [$0] } ?? [])
        guard let last = lastReading(trips: all, refuels: refuels, car: car) else { return nil }
        return last.km + Int(driven(since: last.date, trips: all, now: now).rounded())
    }

    /// Kilometers die na dit moment zijn gereden. De lopende rit moet al in `trips` staan.
    static func driven(since date: Date, until: Date? = nil, trips: [Trip], now: Date) -> Double {
        trips.reduce(0.0) { sum, trip in
            let end = trip.endedAt ?? now
            guard end > date else { return sum }
            let length = end.timeIntervalSince(trip.startedAt)
            guard length > 0 else { return sum + (trip.startedAt <= until ?? .distantFuture ? trip.distanceKm : 0) }
            // Valt het moment halverwege een rit, dan telt het deel van de rit daarna. Dat volgt de stappen van de rit,
            // want naar verhouding van de tijd klopt niet met stops. Zonder stappen kan het niet anders.
            func share(_ moment: Date) -> Double {
                guard moment < end else { return 1 }
                let seconds = max(0, moment.timeIntervalSince(trip.startedAt))
                return trip.distanceShare(after: seconds) ?? seconds / length
            }
            let to = until.map { min($0, end) } ?? end
            return sum + trip.distanceKm * max(0, share(to) - share(max(date, trip.startedAt)))
        }
    }

    public struct Fuel: Equatable, Sendable {
        /// Vanaf welk ijkpunt er is gerekend.
        public enum Source: Equatable, Sendable { case fullTank, volkswagen, dashboard }

        /// Leeg als alleen het bereik bekend is en het verbruik niet.
        public var liters: Double?
        /// Tussen 0 en 1.
        public var level: Double?
        public var rangeKm: Double
        /// Het bereik berust op de fabrieksopgave, omdat er nog geen eigen verbruik is.
        public var isFactory = false
        /// Het ijkpunt, wanneer dat was en wat er sindsdien is gereden. Leeg bij een zelf ingevulde actieradius onderweg.
        public var source: Source?
        public var measuredAt: Date?
        public var drivenKm: Double?
    }

    /// Onderweg: van het bereik op het dashboard terug naar liters. `nil` zolang je verbruik onbekend is.
    public static func fuel(rangeKm: Double, refuels: [Refuel], tankLiters: Double, factory: Double? = nil) -> Fuel? {
        let own = FuelLog.average(FuelLog.consumption(refuels))
        guard tankLiters > 0, let average = own ?? factory, average > 0 else { return nil }
        let liters = min(tankLiters, max(0, rangeKm) * average / 100)
        // Het bereik zelf komt van het dashboard, dus nooit uit de fabrieksopgave.
        return Fuel(liters: liters, level: liters / tankLiters, rangeKm: max(0, rangeKm))
    }

    /// Wat er nog in de tank past. Is dat onbekend of minder dan 5 liter, dan geldt een gewone tankbeurt van 30 liter.
    public static func litersToFill(fuel: Fuel?, tankLiters: Double) -> Double {
        guard let liters = fuel?.liters, tankLiters - liters >= 5 else { return 30 }
        return tankLiters - liters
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
