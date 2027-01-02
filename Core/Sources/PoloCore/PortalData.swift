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
    /// Actieradius in kilometers.
    public var rangeKm: Reading?

    public init(odometer: Reading? = nil, fuelPercent: Reading? = nil, inspectionKm: Reading? = nil, inspectionDays: Reading? = nil,
                oilKm: Reading? = nil, oilDays: Reading? = nil, rangeKm: Reading? = nil) {
        self.odometer = odometer
        self.fuelPercent = fuelPercent
        self.inspectionKm = inspectionKm
        self.inspectionDays = inspectionDays
        self.oilKm = oilKm
        self.oilDays = oilDays
        self.rangeKm = rangeKm
    }

    public var isEmpty: Bool { self == CarData() }

    /// De volgende beurt, uit "nog zoveel km en dagen". Zonder kilometerstand of meetmoment blijft dat deel leeg.
    /// Is de kilometerstand meer dan een dag eerder of later gemeten, dan klopt de optelsom niet en blijven de kilometers leeg.
    public func nextService(km: Reading?, days: Reading?, calendar: Calendar) -> ServicePlan {
        ServicePlan(km: km.flatMap { left in
                        odometer.flatMap { total in
                            if let a = left.measuredAt, let b = total.measuredAt, abs(a.timeIntervalSince(b)) > 86_400 { return nil }
                            return total.value + left.value
                        }
                    },
                    date: days.flatMap { left in left.measuredAt.flatMap { calendar.date(byAdding: .day, value: left.value, to: $0) } })
    }
}

public extension CarData {
    /// De eerstvolgende beurt: van inspectie en olie telt per onderdeel wat het eerst komt.
    func upcomingService(calendar: Calendar) -> ServicePlan {
        let plans = [nextService(km: inspectionKm, days: inspectionDays, calendar: calendar),
                     nextService(km: oilKm, days: oilDays, calendar: calendar)]
        return ServicePlan(km: plans.compactMap(\.km).min(), date: plans.compactMap(\.date).min())
    }

    /// Wat later is gemeten dan wat je al had. Een nieuw bestand kan ook alleen oude metingen herhalen.
    struct News: Equatable, Sendable {
        public var odometer: Bool
        public var fuel: Bool

        public init(odometer: Bool, fuel: Bool) { (self.odometer, self.fuel) = (odometer, fuel) }
    }

    func news(since known: CarData) -> News {
        func isNewer(_ new: [Reading?], _ old: [Reading?]) -> Bool {
            guard let date = new.compactMap({ $0?.measuredAt }).max() else { return false }
            return date > old.compactMap { $0?.measuredAt }.max() ?? .distantPast
        }
        return News(odometer: isNewer([odometer], [known.odometer]), fuel: isNewer([fuelPercent, rangeKm], [known.fuelPercent, known.rangeKm]))
    }

    /// Tankinhoud en actieradius die je samen kunt overnemen.
    struct FuelMeasurement: Equatable, Sendable {
        public var percent: Int?
        public var rangeKm: Int?
        public var readAt: Date

        public init(percent: Int?, rangeKm: Int?, readAt: Date) {
            self.percent = percent
            self.rangeKm = rangeKm
            self.readAt = readAt
        }
    }

    /// `nil` zonder meetmoment. Liggen de twee metingen meer dan een uur uit elkaar, dan telt alleen de nieuwste,
    /// want anders horen ze niet bij dezelfde tank.
    var fuelMeasurement: FuelMeasurement? {
        let dates = [fuelPercent?.measuredAt, rangeKm?.measuredAt].compactMap { $0 }
        guard let newest = dates.max() else { return nil }
        func current(_ reading: Reading?) -> Reading? {
            reading.flatMap { item in item.measuredAt.flatMap { newest.timeIntervalSince($0) <= 3600 ? item : nil } }
        }
        let percent = current(fuelPercent), range = current(rangeKm)
        // Het vroegste moment van de twee: dan gaan er eerder te veel dan te weinig gereden kilometers af.
        let readAt = [percent?.measuredAt, range?.measuredAt].compactMap { $0 }.min() ?? newest
        return FuelMeasurement(percent: percent?.value, rangeKm: range?.value, readAt: readAt)
    }
}

public enum PortalData {
    /// Deze waarden betekenen dat er niets is gemeten.
    private static let empty: Set<Double> = [2_147_483_647, 4_294_967_294, 4_294_967_295]

    /// Wat er uit een of meer ZIP-bestanden samen komt.
    public struct Summary: Equatable, Sendable {
        public var values = CarData()
        public var fieldNames: [String] = []
        /// Alle metingen met een waarde, per gegeven de nieuwste. Zonder chassisnummer, e-mailadres en gebruikers-ID.
        public var fields: [PortalField] = []
        /// Bestanden waarin de lijst met gegevens leeg was.
        public var empty = 0
        public var unreadable = 0
        /// De bestanden horen bij meer dan één auto. Dan wordt er niets overgenomen.
        public var differentCars = false
    }

    /// Voegt de gegevens van een of meer JSON-bestanden samen.
    public static func read(_ files: [Data]) -> (values: CarData, fieldNames: [String]) {
        let summary = read(archives: [files])
        return (summary.values, summary.fieldNames)
    }

    /// Elk onderdeel van `archives` zijn de JSON-bestanden uit één ZIP. Per veld wint de nieuwste meting over alles.
    public static func read(archives: [[Data]]) -> Summary {
        var summary = Summary()
        var entries: [Entry] = []
        var fields: [PortalField] = []
        // Gebruikers-ID's uit het bestand, om ze ook als waarde te herkennen.
        var users: Set<String> = []
        var milesUnit = false
        var names: Set<String> = []
        // Alleen om te vergelijken. Het chassisnummer verlaat deze functie niet.
        var cars: Set<String> = []
        for archive in archives {
            var parsed = 0, emptyLists = 0
            for file in archive {
                guard let json = try? JSONSerialization.jsonObject(with: file) else { continue }
                parsed += 1
                if let vin = (json as? [String: Any])?["vin"] as? String, !vin.isEmpty { cars.insert(vin.uppercased()) }
                for (key, value) in (json as? [String: Any]) ?? [:] where ["userid", "user_id"].contains(key.lowercased()) {
                    if let id = text(of: value), !id.isEmpty { users.insert(id.uppercased()) }
                }
                guard let list = (json as? [String: Any])?["Data"] as? [[String: Any]] else {
                    collectKeys(json, into: &names, depth: 0)
                    continue
                }
                if list.isEmpty { emptyLists += 1 }
                for item in list {
                    guard let name = item["dataFieldName"] as? String else {
                        names.formUnion(item.keys)
                        continue
                    }
                    names.insert(name)
                    let text = item["value"] as? String
                    if name == "mileage.unit", text?.uppercased().hasPrefix("MI") == true { milesUnit = true }
                    let value = text.flatMap(Double.init) ?? (item["value"] as? NSNumber)?.doubleValue
                    let time = (item["timestampUtc"] as? String).flatMap(timestamp)
                    entries.append((name, value, time))
                    if let text = self.text(of: item["value"]), isMeasurement(text) {
                        let key = (item["key"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                        fields.append(PortalField(key: key, name: name, value: text, measuredAt: time))
                    }
                }
            }
            if !archive.isEmpty, parsed == 0 { summary.unreadable += 1 }
            if parsed > 0, emptyLists == parsed { summary.empty += 1 }
        }
        guard cars.count <= 1 else {
            summary.differentCars = true
            return summary
        }

        summary.values = values(entries, miles: milesUnit)
        let secrets = cars.union(users)
        summary.fields = merge([], with: fields.filter { !isPersonal($0, secrets: secrets) })
        summary.fieldNames = names.map(redacted).sorted()
        return summary
    }

    private typealias Entry = (name: String, value: Double?, time: Date?)

    /// De bekende waarden uit de bewaarde metingen.
    public static func values(of fields: [PortalField]) -> CarData {
        values(fields.map { ($0.name, Double($0.value), $0.measuredAt) }, miles: usesMiles(fields))
    }

    private static func values(_ entries: [Entry], miles milesUnit: Bool) -> CarData {
        /// De nieuwste meting. Bij gelijke tijd de hoogste, want oude kopieën staan er ook tussen.
        func latest(_ fields: [String], _ range: ClosedRange<Double>, sign: Double = 1) -> CarData.Reading? {
            entries.compactMap { entry -> (value: Double, time: Date?)? in
                guard fields.contains(entry.name), let value = entry.value, !empty.contains(value), range.contains(value) else { return nil }
                return (value, entry.time)
            }
            .max { ($0.time ?? .distantPast, $0.value) < ($1.time ?? .distantPast, $1.value) }
            .map { CarData.Reading(Int((sign * $0.value).rounded()), at: $0.time) }
        }

        // Rekent de auto in mijlen, dan is ook de actieradius in mijlen. Nul telt niet: zo kan een veld heten dat deze auto niet kent.
        func range(_ field: String) -> CarData.Reading? { milesUnit ? nil : latest([field], 1...2000) }

        /// De eerste, tenzij de tweede later is gemeten.
        func newest(_ first: CarData.Reading?, _ second: CarData.Reading?) -> CarData.Reading? {
            guard let first, let second else { return first ?? second }
            return (second.measuredAt ?? .distantPast) > (first.measuredAt ?? .distantPast) ? second : first
        }

        return CarData(
            odometer: latest(milesUnit ? ["mileage"] : ["mileage", "mileage.value"], 1...2_000_000),
            fuelPercent: latest(["fuel_level_current_level"], 0...100),
            inspectionKm: latest(["maintenance_interval_distance_until_inspection"], -100_000...100_000, sign: -1),
            inspectionDays: latest(["maintenance_interval__time_until_inspection"], -3_000...3_000, sign: -1),
            oilKm: latest(["maintenance_interval_distance_until_oil_change"], -100_000...100_000, sign: -1),
            oilDays: latest(["maintenance_interval__time_until_oil_change"], -3_000...3_000, sign: -1),
            rangeKm: newest(range("cruising_range_combined"), range("cruising_range_primary_engine")))
    }

    /// Voegt metingen samen. Per gegeven wint de nieuwste; een meting zonder tijd verliest van een met tijd.
    /// Bij gelijke tijd wint het hoogste getal, net als bij de bekende waarden, en anders de laatst gelezene.
    public static func merge(_ old: [PortalField], with new: [PortalField]) -> [PortalField] {
        var result: [PortalField] = []
        var places: [String: Int] = [:]
        for field in old + new {
            guard let place = places[field.id] else {
                places[field.id] = result.count
                result.append(field)
                continue
            }
            let current = result[place]
            let before = current.measuredAt ?? .distantPast, after = field.measuredAt ?? .distantPast
            var wins = after > before
            if after == before {
                if let a = Double(current.value), let b = Double(field.value) { wins = b >= a } else { wins = true }
            }
            if wins { result[place] = field }
        }
        return result
    }

    /// Een waarde uit het bestand als tekst. Lijsten en objecten doen niet mee.
    private static func text(of value: Any?) -> String? {
        if let text = value as? String { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let number = value as? NSNumber else { return nil }
        if String(cString: number.objCType) == "c" { return number.boolValue ? "true" : "false" }
        return number.stringValue
    }

    private static func isMeasurement(_ text: String) -> Bool {
        !text.isEmpty && !(Double(text).map { empty.contains($0) } ?? false)
    }

    private static func isPersonal(_ field: PortalField, secrets: Set<String>) -> Bool {
        let name = field.name.lowercased(), value = field.value
        let plain = name.filter { $0.isLetter || $0.isNumber }
        if redacted(field.name) != field.name || words(name).contains("vin")
            || ["userid", "email", "chassis", "vehicleidentification"].contains(where: plain.contains) { return true }
        if secrets.contains(where: { value.uppercased().contains($0) && $0.count >= 6 }) || secrets.contains(value.uppercased()) { return true }
        // Een lang getal achter de komma is een meting en geen nummer van iemand.
        if value.range(of: #"^-?\d{1,9}\.\d+$"#, options: .regularExpression) != nil { return false }
        return redacted(value) != value
    }

    /// Wat je na het lezen moet weten over bestanden die niets opleverden.
    public static func notices(total: Int, empty: Int, unreadable: Int, tooLarge: Int) -> [String] {
        if total > 0, empty == total {
            let which = total == 1 ? "In dit bestand zitten" : "In deze bestanden zitten"
            return ["\(which) geen gegevens. Dat is normaal als de auto stilstond. Er is niets veranderd."]
        }
        var result: [String] = []
        if empty > 0 { result.append("In \(empty) van de \(total) bestanden zaten geen gegevens.") }
        if unreadable > 0 {
            result.append(total == 1 ? "Deze ZIP is niet te lezen."
                          : "\(unreadable) van de \(total) bestanden \(unreadable == 1 ? "was" : "waren") niet te lezen.")
        }
        if tooLarge > 0 {
            result.append(total == 1 ? "Dit bestand is te groot."
                          : "\(tooLarge) van de \(total) bestanden \(tooLarge == 1 ? "was" : "waren") te groot.")
        }
        return result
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
