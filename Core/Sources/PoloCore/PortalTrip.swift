import Foundation

/// De ritcijfers van de boordcomputer, zoals `cycle_data_average_fuel_consumption`.
/// Eenheden: verbruik in tienden van een liter per 100 km, tijd in minuten, afstand in km en snelheid in km/u.
enum PortalTrip {
    private static let periods = [("short_term_data_", "Sinds vertrek"), ("cycle_data_", "Sinds tanken"), ("long_term_data_", "Lange termijn")]
    private static let parts = [
        "average_fuel_consumption": "verbruik",
        "mileage": "afstand",
        "start_mileage": "beginstand",
        "travel_time": "rijtijd",
        "average_speed": "gemiddelde snelheid",
        "average_recuperation": "teruggewonnen energie",
        "average_electr_engine_consumption": "stroomverbruik",
        "average_aux_consumer_consumption": "verbruik van apparaten",
        "average_gas_consumption": "gasverbruik",
        "zero_emission_distance": "elektrische afstand",
        "range_gain_distance": "gewonnen bereik",
    ]
    /// Bij een benzineauto altijd nul.
    private static let otherDrives: Set<String> = [
        "average_recuperation", "average_electr_engine_consumption", "average_aux_consumer_consumption",
        "average_gas_consumption", "zero_emission_distance", "range_gain_distance",
    ]

    private static func split(_ name: String) -> (period: String, part: String)? {
        periods.first { name.hasPrefix($0.0) }.map { ($0.1, String(name.dropFirst($0.0.count))) }
    }

    static func title(_ name: String) -> String? {
        split(name).flatMap { found in parts[found.part].map { "\(found.period), \($0)" } }
    }

    static func isUnused(_ field: PortalField) -> Bool {
        split(field.name).map { otherDrives.contains($0.part) } == true && Double(field.value) == 0
    }

    /// `nil` als de eenheid niet zeker is.
    static func display(_ field: PortalField, miles: Bool) -> String? {
        guard !miles, let part = split(field.name)?.part, let number = Double(field.value), number >= 0, number < 10_000_000 else { return nil }
        switch part {
        case "average_fuel_consumption": return "\(Dutch.number(number / 10, decimals: 1)) l/100 km"
        case "mileage", "start_mileage": return "\(Dutch.number(number)) km"
        case "travel_time": return Dutch.duration(number * 60)
        case "average_speed": return "\(Dutch.number(number)) km/u"
        default: return nil
        }
    }
}
