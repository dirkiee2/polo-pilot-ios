import Foundation

/// Wat er uit een bestand van het EU Data Act-portaal van Volkswagen is gelezen.
/// Het chassisnummer en de gebruiker staan in hetzelfde bestand, maar worden niet gelezen.
public struct CarData: Equatable, Sendable {
    public struct Reading: Equatable, Sendable {
        public var value: Int
        public var measuredAt: Date?

        public init(_ value: Int, at measuredAt: Date?) {
            self.value = value
            self.measuredAt = measuredAt
        }
    }

    public var odometer: Reading?
    /// Tankinhoud in procenten.
    public var fuelPercent: Reading?
    /// Nog te gaan. Onder nul is te laat. Volkswagen levert het andersom: negatief is wat je nog hebt.
    public var inspectionKm: Reading?
    public var inspectionDays: Reading?
    public var oilKm: Reading?
    public var oilDays: Reading?

    public init(odometer: Reading? = nil, fuelPercent: Reading? = nil, inspectionKm: Reading? = nil, inspectionDays: Reading? = nil,
                oilKm: Reading? = nil, oilDays: Reading? = nil) {
        self.odometer = odometer
        self.fuelPercent = fuelPercent
        self.inspectionKm = inspectionKm
        self.inspectionDays = inspectionDays
        self.oilKm = oilKm
        self.oilDays = oilDays
    }

    public var isEmpty: Bool { self == CarData() }

    /// De volgende beurt, uit "nog zoveel km en dagen". Zonder kilometerstand of meetmoment blijft dat deel leeg.
    public func nextService(km: Reading?, days: Reading?, calendar: Calendar) -> ServicePlan {
        ServicePlan(km: km.flatMap { left in odometer.map { $0.value + left.value } },
                    date: days.flatMap { left in left.measuredAt.flatMap { calendar.date(byAdding: .day, value: left.value, to: $0) } })
    }
}

public enum PortalData {
    /// Deze waarden betekenen dat er niets is gemeten.
    private static let empty: Set<Double> = [2_147_483_647, 4_294_967_294, 4_294_967_295]

    /// Voegt de gegevens van een of meer JSON-bestanden samen.
    public static func read(_ files: [Data]) -> (values: CarData, fieldNames: [String]) {
        var entries: [(name: String, value: Double?, time: Date?)] = []
        var milesUnit = false
        var names: Set<String> = []
        for file in files {
            guard let json = try? JSONSerialization.jsonObject(with: file) else { continue }
            guard let list = (json as? [String: Any])?["Data"] as? [[String: Any]] else {
                collectKeys(json, into: &names, depth: 0)
                continue
            }
            for item in list {
                guard let name = item["dataFieldName"] as? String else {
                    names.formUnion(item.keys)
                    continue
                }
                names.insert(name)
                let text = item["value"] as? String
                if name == "mileage.unit", text?.uppercased().hasPrefix("MI") == true { milesUnit = true }
                let value = text.flatMap(Double.init) ?? (item["value"] as? NSNumber)?.doubleValue
                entries.append((name, value, (item["timestampUtc"] as? String).flatMap(timestamp)))
            }
        }

        /// De nieuwste meting. Bij gelijke tijd de hoogste, want oude kopieën staan er ook tussen.
        func latest(_ fields: [String], _ range: ClosedRange<Double>, sign: Double = 1) -> CarData.Reading? {
            entries.compactMap { entry -> (value: Double, time: Date?)? in
                guard fields.contains(entry.name), let value = entry.value, !empty.contains(value), range.contains(value) else { return nil }
                return (value, entry.time)
            }
            .max { ($0.time ?? .distantPast, $0.value) < ($1.time ?? .distantPast, $1.value) }
            .map { CarData.Reading(Int((sign * $0.value).rounded()), at: $0.time) }
        }

        let data = CarData(
            odometer: latest(milesUnit ? ["mileage"] : ["mileage", "mileage.value"], 1...2_000_000),
            fuelPercent: latest(["fuel_level_current_level"], 0...100),
            inspectionKm: latest(["maintenance_interval_distance_until_inspection"], -100_000...100_000, sign: -1),
            inspectionDays: latest(["maintenance_interval__time_until_inspection"], -3_000...3_000, sign: -1),
            oilKm: latest(["maintenance_interval_distance_until_oil_change"], -100_000...100_000, sign: -1),
            oilDays: latest(["maintenance_interval__time_until_oil_change"], -3_000...3_000, sign: -1))
        return (data, names.map(redacted).sorted())
    }

    /// Haalt alles weg wat een chassisnummer of e-mailadres kan zijn, voor namen die je doorgeeft.
    public static func redacted(_ name: String) -> String {
        if name.contains("@") { return "…" }
        return name.replacingOccurrences(of: #"(?=[A-Za-z]*[0-9])[A-Za-z0-9]{11,}"#, with: "…", options: .regularExpression)
    }

    private static func collectKeys(_ json: Any, into names: inout Set<String>, depth: Int) {
        guard depth < 6, names.count < 100 else { return }
        if let object = json as? [String: Any] {
            for (key, value) in object {
                names.insert(key)
                collectKeys(value, into: &names, depth: depth + 1)
            }
        } else if let list = json as? [Any] {
            for value in list.prefix(20) { collectKeys(value, into: &names, depth: depth + 1) }
        }
    }

    private static func timestamp(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
