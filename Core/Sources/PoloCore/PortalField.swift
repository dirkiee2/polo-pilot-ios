import Foundation

/// Eén meting uit een bestand van Volkswagen, ook als de app het gegeven niet kent.
public struct PortalField: Codable, Equatable, Sendable, Identifiable {
    /// Het nummer van het gegeven bij Volkswagen. Twee gegevens kunnen dezelfde naam hebben.
    public var key: String?
    public var name: String
    public var value: String
    public var measuredAt: Date?

    public var id: String { key ?? name }

    public init(key: String? = nil, name: String, value: String, measuredAt: Date? = nil) {
        self.key = key
        self.name = name
        self.value = value
        self.measuredAt = measuredAt
    }
}

/// De kopjes onder *Alle gegevens*, in deze volgorde.
public enum PortalGroup: String, CaseIterable, Sendable {
    case driving = "Rijden en verbruik"
    case fuel = "Brandstof en bereik"
    case maintenance = "Onderhoud"
    case warnings = "Waarschuwingen"
    case status = "Status"
    case other = "Overig"
}

public extension PortalData {
    /// Alleen namen waarvan de betekenis zeker is.
    private static let titles: [String: String] = [
        "mileage": "Kilometerstand",
        "mileage.value": "Kilometerstand",
        "mileage.unit": "Eenheid van de kilometerstand",
        "fuel_level_current_level": "Tankinhoud",
        "cruising_range_combined": "Bereik totaal",
        "cruising_range_primary_engine": "Bereik eerste motor",
        "cruising_range_secondary_engine": "Bereik tweede motor",
        "maintenance_interval_distance_until_inspection": "Inspectie, kilometers",
        "maintenance_interval__time_until_inspection": "Inspectie, dagen",
        "maintenance_interval_distance_until_oil_change": "Olie verversen, kilometers",
        "maintenance_interval__time_until_oil_change": "Olie verversen, dagen",
        "oil_level_actual_level": "Oliepeil",
        "outside_temperature": "Buitentemperatuur",
        "current_speed": "Snelheid",
        "clampstate": "Contact",
        "state_of_charge": "Accuniveau",
        "charging_state": "Laadstatus",
        "plug_state": "Stekker",
        "remaining_charging_time": "Resterende laadtijd",
    ]

    static func knownTitle(_ name: String) -> String? { titles[name] ?? PortalTrip.title(name) }

    /// De Nederlandse naam, of de veldnaam leesbaar gemaakt: `driving_mode_state` wordt "Driving mode state".
    static func title(_ name: String) -> String {
        if let known = knownTitle(name) { return known }
        let text = name.split(whereSeparator: { "_. ".contains($0) }).joined(separator: " ")
        return text.isEmpty ? name : text.prefix(1).uppercased() + text.dropFirst()
    }

    internal static func words(_ name: String) -> [String] {
        name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// De volgorde telt: `fuel_consumption` hoort bij verbruik en een olielampje bij de waarschuwingen.
    static func group(_ name: String) -> PortalGroup {
        if PortalTrip.title(name) != nil { return .driving }
        if name == "clampstate" { return .status }
        let parts = words(name)
        func has(_ starts: [String]) -> Bool { parts.contains { part in starts.contains { part.hasPrefix($0) } } }
        if has(["warn", "alarm", "fault", "error", "defect"]) { return .warnings }
        if has(["maintenance", "inspection", "service", "oil", "tyre", "tire", "brake", "washer", "wiper"]) { return .maintenance }
        if has(["consumption"]) { return .driving }
        if has(["fuel", "range", "tank", "soc", "charg", "battery", "energy", "plug", "adblue"]) { return .fuel }
        if has(["mileage", "odometer", "speed", "trip", "driv", "distance", "gear", "engine", "rpm"]) { return .driving }
        if has(["state", "status", "door", "window", "lock", "light", "lid", "hood", "trunk", "roof", "park", "ignition",
                "temperature", "mode"]) { return .status }
        return .other
    }

    /// Per kopje op naam gesorteerd. `query` zoekt in de naam, de veldnaam en de waarde.
    static func grouped(_ fields: [PortalField], query: String = "") -> [(group: PortalGroup, fields: [PortalField])] {
        let search = query.trimmingCharacters(in: .whitespaces)
        let miles = usesMiles(fields)
        let found = search.isEmpty ? fields : fields.filter { field in
            [title(field.name), field.name, display(field, miles: miles)].contains { $0.localizedStandardContains(search) }
        }
        let groups = Dictionary(grouping: found) { PortalTrip.isUnused($0) ? .other : group($0.name) }
        return PortalGroup.allCases.compactMap { group in
            groups[group].map { list in
                (group, list.sorted { (title($0.name).lowercased(), $0.name, $0.id) < (title($1.name).lowercased(), $1.name, $1.id) })
            }
        }
    }

    static func usesMiles(_ fields: [PortalField]) -> Bool {
        fields.contains { $0.name == "mileage.unit" && $0.value.uppercased().hasPrefix("MI") }
    }

    /// "nog 300 km" of "2 dagen te laat".
    static func left(_ value: Int, _ unit: String) -> String {
        value < 0 ? "\(Dutch.number(Double(-value))) \(unit) te laat" : "nog \(Dutch.number(Double(value))) \(unit)"
    }

    /// De waarde zoals je hem leest. Een eenheid alleen als die zeker is.
    static func display(_ field: PortalField, miles: Bool) -> String {
        let value = field.value
        switch value.lowercased() {
        case "true": return "Ja"
        case "false": return "Nee"
        default: break
        }
        if let trip = PortalTrip.display(field, miles: miles) { return trip }
        if field.name == "clampstate" {
            switch value.lowercased() {
            case "clamp_15_on": return "Aan"
            case "clamp_s_off", "clamp_s_on_clamp_15_off": return "Uit"
            default: return value
            }
        }
        // Voorloopnullen en heel lange getallen zijn eerder codes dan hoeveelheden.
        guard value.range(of: #"^-?(0|[1-9]\d{0,11})(\.\d+)?$"#, options: .regularExpression) != nil, let number = Double(value),
              !words(field.name).contains(where: { ["year", "code", "id", "version"].contains($0) }) else { return value }
        let distance = miles ? nil : "km"
        // Volkswagen levert onderhoud andersom: negatief is wat je nog hebt.
        if field.name.hasPrefix("maintenance_interval"), abs(number) <= 100_000 {
            let remaining = -Int(number.rounded())
            if field.name.contains("_time_until_") { return left(remaining, remaining.magnitude == 1 ? "dag" : "dagen") }
            if field.name.contains("_distance_until_"), let distance { return left(remaining, distance) }
        }
        let decimals = value.split(separator: ".").dropFirst().first.map { min($0.count, 6) } ?? 0
        let text = Dutch.number(number, decimals: decimals)
        switch field.name {
        case "mileage", "mileage.value", "cruising_range_combined", "cruising_range_primary_engine", "cruising_range_secondary_engine":
            return distance.map { "\(text) \($0)" } ?? text
        case "fuel_level_current_level", "state_of_charge": return "\(text)%"
        case "oil_level_actual_level": return "\(Dutch.number(number))%"
        // In tienden van een kelvin. Buiten -50 tot 60 graden is het iets anders.
        case "outside_temperature" where (2231...3331).contains(number): return "\(Dutch.number(number / 10 - 273.15)) °C"
        case "current_speed": return miles ? text : "\(text) km/u"
        default: return text
        }
    }
}
