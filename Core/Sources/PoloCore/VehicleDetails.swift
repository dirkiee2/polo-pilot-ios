import Foundation

/// Een terugroepactie zoals de RDW die bij een kenteken meldt.
public struct Recall: Codable, Identifiable, Equatable, Sendable {
    public var code: String
    public var statusCode: String?
    public var status: String?
    public var defect: String?
    public var consequences: String?
    public var remedy: String?
    public var phone: String?
    public var producer: String?
    public var risk: String?
    public var announcedAt: Date?

    public var id: String { code }
    /// Alleen *herstel gemeld* (P) geldt als afgehandeld. Een onbekende status blijft open.
    public var isOpen: Bool { statusCode != "P" }

    /// Alleen cijfers en een plus, voor `tel:`. `nil` als er geen bruikbaar nummer staat.
    public var dialNumber: String? {
        guard let phone, let range = phone.range(of: #"\+?\d[\d\s\-()]{5,}\d"#, options: .regularExpression) else { return nil }
        let number = phone[range].replacingOccurrences(of: "(0)", with: "").filter { "+0123456789".contains($0) }
        return number.count >= 7 ? number : nil
    }

    public init(code: String, statusCode: String? = nil, status: String? = nil, defect: String? = nil, consequences: String? = nil,
                remedy: String? = nil, phone: String? = nil, producer: String? = nil, risk: String? = nil, announcedAt: Date? = nil) {
        self.code = code
        self.statusCode = statusCode
        self.status = status
        self.defect = defect
        self.consequences = consequences
        self.remedy = remedy
        self.phone = phone
        self.producer = producer
        self.risk = risk
        self.announcedAt = announcedAt
    }
}

/// Wat de RDW over de auto weet. Alles is optioneel: ontbreekt iets, dan is het onbekend.
public struct VehicleDetails: Codable, Equatable, Sendable {
    /// Kenteken zonder streepjes, om te zien of het is gewijzigd.
    public var plate: String?
    public var fetchedAt: Date?

    public var brand: String?
    public var model: String?
    public var color: String?
    public var firstAdmission: Date?
    public var listPrice: Int?
    public var massReady: Int?
    public var towBraked: Int?
    public var towUnbraked: Int?
    public var insured: Bool?
    public var odometerVerdict: String?
    public var inspectionDue: Date?
    public var openRecallIndicator: Bool?

    public var fuel: String?
    /// WLTP gecombineerd, l/100 km.
    public var consumption: Double?
    public var powerKW: Double?
    public var emissionCode: String?
    public var emissionLevel: String?

    /// `nil`: nog niet opgehaald. Leeg: de RDW meldt er geen.
    public var recalls: [Recall]?
    public var recallsCheckedAt: Date?

    public init() {}

    public var openRecalls: [Recall] { recalls?.filter(\.isOpen) ?? [] }

    /// `nil` als er niets over bekend is.
    public var hasOpenRecall: Bool? {
        if openRecallIndicator == true || !openRecalls.isEmpty { return true }
        return openRecallIndicator == nil && recalls == nil ? nil : false
    }

    /// Alleen een benzine- of dieselcijfer is bruikbaar voor de tank.
    public var factoryConsumption: Double? {
        guard let consumption, (2...30).contains(consumption), let fuel, fuel == "Benzine" || fuel == "Diesel" else { return nil }
        return consumption
    }
}

// MARK: - RDW

public enum RDW {
    public static let registry = URL(string: "https://terugroepregister.rdw.nl")!

    public enum Source: String, CaseIterable, Sendable {
        case registration = "m9d7-ebf2", fuel = "8ys7-d773", status = "t49b-isb7", actions = "j9yg-7rg9", risks = "9ihi-jgpf"
    }

    public static func url(_ source: Source, plate: String) -> URL? {
        guard LicensePlate.isValid(plate) else { return nil }
        return url(source, [URLQueryItem(name: "kenteken", value: LicensePlate.normalized(plate))])
    }

    /// Uitleg en risico van meerdere acties in één verzoek.
    public static func url(_ source: Source, codes: [String]) -> URL? {
        let clean = codes.map { $0.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }.filter { !$0.isEmpty }
        guard !clean.isEmpty else { return nil }
        let list = clean.map { "'\($0)'" }.joined(separator: ",")
        return url(source, [URLQueryItem(name: "$where", value: "referentiecode_rdw in(\(list))")])
    }

    private static func url(_ source: Source, _ items: [URLQueryItem]) -> URL? {
        var parts = URLComponents(string: "https://opendata.rdw.nl/resource/\(source.rawValue).json")
        parts?.queryItems = items
        return parts?.url
    }

    /// De antwoorden van de RDW. `nil` betekent dat dat verzoek mislukte.
    public struct Answers: Sendable {
        public var registration: Data?, fuel: Data?, status: Data?, actions: Data?, risks: Data?

        public init(registration: Data? = nil, fuel: Data? = nil, status: Data? = nil, actions: Data? = nil, risks: Data? = nil) {
            self.registration = registration
            self.fuel = fuel
            self.status = status
            self.actions = actions
            self.risks = risks
        }
    }

    public enum Outcome: Equatable, Sendable {
        case unreachable
        case unknownPlate
        /// `isComplete` is `false` als een deel mislukte. Dat deel komt dan van de vorige keer, of is onbekend.
        case details(VehicleDetails, isComplete: Bool)
    }

    /// Codes van de acties bij dit kenteken, voor de tweede ronde verzoeken.
    public static func codes(status: Data?) -> [String] { rows(status).map { $0.compactMap { $0["referentiecode_rdw"] } } ?? [] }

    public static func combine(_ answers: Answers, plate: String, previous: VehicleDetails?, now: Date) -> Outcome {
        let plate = LicensePlate.normalized(plate)
        let registration = rows(answers.registration), fuel = rows(answers.fuel), status = rows(answers.status)
        guard registration != nil || fuel != nil || status != nil else { return .unreachable }
        if registration?.isEmpty == true { return .unknownPlate }

        // Gegevens van een ander kenteken tellen nooit mee.
        let old = previous?.plate == plate ? previous : nil
        var result = old ?? VehicleDetails()
        result.plate = plate
        result.fetchedAt = now

        if let row = registration?.first {
            result.brand = text(row["merk"])?.capitalized
            result.model = text(row["handelsbenaming"])?.capitalized
            result.color = text(row["eerste_kleur"])?.lowercased()
            result.firstAdmission = date(row["datum_eerste_toelating"])
            result.listPrice = whole(row["catalogusprijs"])
            result.massReady = whole(row["massa_rijklaar"])
            result.towBraked = whole(row["maximum_trekken_massa_geremd"])
            result.towUnbraked = whole(row["maximum_massa_trekken_ongeremd"])
            result.insured = yesNo(row["wam_verzekerd"])
            result.odometerVerdict = text(row["tellerstandoordeel"])
            result.inspectionDue = date(row["vervaldatum_apk"])
            result.openRecallIndicator = yesNo(row["openstaande_terugroepactie_indicator"])
        }
        if let fuel {
            let sorted = fuel.sorted { (whole($0["brandstof_volgnummer"]) ?? 0) < (whole($1["brandstof_volgnummer"]) ?? 0) }
            let names = sorted.compactMap { text($0["brandstof_omschrijving"]) }
            result.fuel = names.isEmpty ? nil : names.joined(separator: " en ")
            result.consumption = sorted.lazy.compactMap { $0["brandstof_verbruik_gecombineerd_wltp"].flatMap(Double.init) }.first
            result.powerKW = sorted.lazy.compactMap { $0["nettomaximumvermogen"].flatMap(Double.init) }.first
            result.emissionCode = sorted.lazy.compactMap { text($0["emissiecode_omschrijving"]) }.first
            result.emissionLevel = sorted.lazy.compactMap { text($0["uitlaatemissieniveau"]) }.first
        }
        var complete = registration != nil && fuel != nil && status != nil
        if let status {
            let actions = rows(answers.actions), risks = rows(answers.risks)
            if !status.isEmpty, actions == nil || risks == nil { complete = false }
            result.recalls = status.compactMap { row in
                guard let code = row["referentiecode_rdw"] else { return nil }
                var recall = old?.recalls?.first { $0.code == code } ?? Recall(code: code)
                recall.statusCode = row["code_status"]
                recall.status = text(row["status"])
                if let action = actions?.first(where: { $0["referentiecode_rdw"] == code }) {
                    recall.defect = text(action["omschrijving_defect"])
                    recall.consequences = text(action["materi_le_gevolgen"])
                    recall.remedy = text(action["beschrijving_van_het_herstel"])
                    recall.phone = text(action["meer_informatie_via_telefoonnummer"])
                    recall.producer = text(action["meldende_producent_distributeur"])
                    recall.announcedAt = date(action["datum_aankondiging_producent"])
                }
                if let risks {
                    let found = risks.filter { $0["referentiecode_rdw"] == code }.compactMap { text($0["mogelijk_gevaar"]) }
                    if !found.isEmpty { recall.risk = found.joined(separator: ", ") }
                }
                return recall
            }
            .sorted { ($0.isOpen ? 0 : 1, $0.code) < ($1.isOpen ? 0 : 1, $1.code) }
            result.recallsCheckedAt = now
        }
        return .details(result, isComplete: complete)
    }

    /// Wat er nieuw is sinds de vorige keer, als tekst voor een melding. `nil` als er niets te melden is.
    public static func news(from old: VehicleDetails?, to new: VehicleDetails) -> String? {
        guard let old, old.plate == new.plate else { return nil }
        var parts: [String] = []
        let known = Set(old.openRecalls.map(\.code))
        if new.openRecalls.contains(where: { !known.contains($0.code) }) || (old.hasOpenRecall == false && new.hasOpenRecall == true) {
            parts.append("Er is een nieuwe terugroepactie.")
        }
        if let before = old.inspectionDue, let after = new.inspectionDue, before != after {
            parts.append("Je APK-datum is nu \(Dutch.day(after)).")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// De maandcontrole kijkt of het laatste antwoord, ook over terugroepacties, ouder is dan 30 dagen.
    public static func isDue(_ details: VehicleDetails?, now: Date) -> Bool {
        guard let fetched = details?.fetchedAt, let checked = details?.recallsCheckedAt else { return true }
        return now.timeIntervalSince(min(fetched, checked)) > 30 * 86_400
    }

    /// Elke waarde als tekst; de RDW stuurt ook getallen als tekst.
    private static func rows(_ data: Data?) -> [[String: String]]? {
        guard let data, let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        return list.map { row in row.compactMapValues { $0 as? String } }
    }

    /// De RDW vult lege velden met tekst als *Niet geregistreerd* of *(Nog) niet bekend*.
    private static func text(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        let lower = value.lowercased()
        return ["niet geregistreerd", "(nog) niet bekend", "niet bekend", "n.v.t.", "geen verstrekking in open data"].contains(lower) ? nil : value
    }

    private static func whole(_ value: String?) -> Int? { value.flatMap(Int.init) }
    private static func yesNo(_ value: String?) -> Bool? { value == "Ja" ? true : value == "Nee" ? false : nil }

    /// Midden op de dag, zodat de datum in elke tijdzone hier dezelfde blijft.
    static func date(_ value: String?) -> Date? {
        guard let value, value.count == 8, let number = Int(value) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current
        return calendar.date(from: DateComponents(year: number / 10_000, month: number / 100 % 100, day: number % 100, hour: 12))
    }
}
