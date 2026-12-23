import Foundation

/// Stations vergelijken op wat omrijden oplevert.
public enum DetourRanking {
    /// Soort benzine, voor zover de naam van de bron dat zegt. Onbekende namen blijven apart.
    public static func kind(_ product: String) -> String {
        switch product {
        // Super 95 komt van de Oostenrijkse prijsdienst en is daar sinds 2023 bijna overal E10 (ÖAMTC).
        case "Euro 95 (E10)", "SP95-E10", "Super 95": "Euro 95 (E10)"
        case "Super 95 (E5)", "SP95", "Benzina, zelf tanken", "Benzina, bediend": "Super 95 (E5)"
        case "SP98": "Super 98 (E5)"
        default: product
        }
    }

    public struct Selection: Equatable, Sendable {
        public var stations: [FuelStation]
        /// De soort die wordt vergeleken.
        public var kind: String?
        /// Soorten die niet meedoen.
        public var skipped: [String]
    }

    /// De 3 goedkoopste en de 2 dichtstbijzijnde van één soort benzine. Eerst de soort die je zelf kiest;
    /// zijn daar geen twee stations van, dan de soort met de meeste stations.
    public static func candidates(_ stations: [FuelStation], grade: FuelGrade) -> Selection {
        let priced = FuelSource.ranked(stations)
        let groups = Dictionary(grouping: priced) { kind($0.product) }
        let preferred = kind(grade.label)
        let chosen = (groups[preferred]?.count ?? 0) >= 2 ? preferred
            : groups.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
        let same = chosen.flatMap { groups[$0] } ?? []
        let nearest = same.sorted { $0.distanceKm < $1.distanceKm }.prefix(2)
        var seen: Set<String> = []
        let picked = (Array(same.prefix(3)) + nearest).filter { seen.insert($0.id).inserted }
        return Selection(stations: picked, kind: chosen, skipped: groups.keys.filter { $0 != chosen }.sorted())
    }

    /// Een station met de omweg ten opzichte van de directe route.
    public struct Option: Equatable, Sendable {
        public var station: FuelStation
        public var extraKm: Double
        public var extraMinutes: Double

        /// Door afronding kan een route via een station korter lijken dan de directe. Dat telt als nul.
        public init(station: FuelStation, viaKm: Double, viaMinutes: Double, directKm: Double, directMinutes: Double) {
            self.station = station
            extraKm = max(0, viaKm - directKm)
            extraMinutes = max(0, viaMinutes - directMinutes)
        }
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public var station: FuelStation
        /// Meer dan het station langs je route.
        public var extraKm: Double
        public var extraMinutes: Double
        /// Netto voordeel in euro, onder nul zijn meerkosten. `nil` voor het station langs je route zelf.
        public var net: Double?
        public var id: String { station.id }
    }

    /// Het station met de kleinste omweg is het ijkpunt. Van de andere telt alleen wat ze extra vragen.
    /// Beste eerst. Met minder dan twee stations valt er niets te vergelijken en is de lijst leeg.
    public static func rank(_ options: [Option], liters: Double, consumption: Double) -> [Row] {
        let priced = options.filter { ($0.station.price ?? 0) > 0 }
        guard priced.count >= 2,
              let base = priced.min(by: { ($0.extraKm, $0.station.price ?? 0) < ($1.extraKm, $1.station.price ?? 0) }),
              let basePrice = base.station.price else { return [] }
        return priced.map { option in
            let km = max(0, option.extraKm - base.extraKm)
            let detour = Detour(routePrice: basePrice, detourPrice: option.station.price ?? basePrice, liters: liters,
                                extraKm: km, consumption: consumption)
            return Row(station: option.station, extraKm: km, extraMinutes: max(0, option.extraMinutes - base.extraMinutes),
                       net: option.station.id == base.station.id ? nil : detour.net)
        }
        .sorted { ($0.net ?? 0, $1.extraKm) > ($1.net ?? 0, $0.extraKm) }
    }
}
