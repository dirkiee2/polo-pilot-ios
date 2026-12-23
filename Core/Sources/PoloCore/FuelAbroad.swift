import Foundation

/// Frankrijk: data.economie.gouv.fr, "Prix des carburants en France, flux instantané". Prijzen in euro per liter.
enum FrenchFuel {
    static func url(latitude: String, longitude: String, grade: FuelGrade) -> URL? {
        let point = "geom'POINT(\(longitude) \(latitude))'"
        let priced = grade == .e10 ? "e10_prix is not null" : "(sp95_prix is not null or sp98_prix is not null)"
        var parts = URLComponents(string: "https://data.economie.gouv.fr/api/explore/v2.1/catalog/datasets/prix-des-carburants-en-france-flux-instantane-v2/records")
        parts?.queryItems = [
            URLQueryItem(name: "where", value: "within_distance(geom, \(point), \(Int(FuelSource.radiusKm))km) and \(priced)"),
            // De dienst geeft er hooguit 100: bij E10 de goedkoopste, anders de dichtstbijzijnde.
            URLQueryItem(name: "order_by", value: grade == .e10 ? "e10_prix" : "distance(geom, \(point))"),
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "select", value: "id,adresse,ville,pop,geom,e10_prix,e10_maj,sp95_prix,sp95_maj,sp98_prix,sp98_maj"),
        ]
        return parts?.url
    }

    private struct Reply: Decodable { var results: [Record] }

    private struct Record: Decodable {
        struct Point: Decodable { var lat: Double; var lon: Double }
        var id: Int
        var adresse: String?, ville: String?, pop: String?
        var geom: Point?
        var e10_prix: Double?, sp95_prix: Double?, sp98_prix: Double?
        var e10_maj: String?, sp95_maj: String?, sp98_maj: String?
    }

    static func stations(_ data: Data, grade: FuelGrade, latitude: Double, longitude: Double, now: Date) throws -> [FuelStation] {
        // De tijden staan als +00:00 in het antwoord, maar zijn Franse tijd.
        let dates = FuelDate(format: "yyyy-MM-dd'T'HH:mm:ss", zone: "Europe/Paris")
        return try JSONDecoder().decode(Reply.self, from: data).results.compactMap { record in
            guard let point = record.geom else { return nil }
            // E5 is in Frankrijk SP95. Veel stations hebben alleen SP98, ook E5.
            let found: (price: Double?, time: String?, product: String) = switch grade {
            case .e10: (record.e10_prix, record.e10_maj, "SP95-E10")
            case .e5 where record.sp95_prix != nil: (record.sp95_prix, record.sp95_maj, "SP95")
            case .e5: (record.sp98_prix, record.sp98_maj, "SP98")
            }
            let updated = found.time.flatMap { dates.date(String($0.prefix(19))) }
            guard let price = found.price, FuelAge.isRecent(updated, now: now) else { return nil }
            let town = record.ville ?? ""
            // De bron kent geen merk of naam.
            return FuelStation(
                id: "fr-\(record.id)",
                name: record.pop == "A" ? "Tankstation langs de snelweg" : "Tankstation \(town)",
                address: [record.adresse, record.ville].compactMap { $0 }.joined(separator: ", "),
                latitude: point.lat, longitude: point.lon,
                distanceKm: FuelDate.kilometers(latitude, longitude, point.lat, point.lon),
                price: price, isOpen: nil, product: found.product, updatedAt: updated
            )
        }
    }
}

/// Italië: open data van het MIMIT. Twee landelijke CSV-bestanden van enkele MB, met `|` als scheidingsteken.
/// Ze bevatten de stand van 8 uur op de dag ervoor. Prijzen in euro per liter.
public enum ItalianFuel {
    public static let urls = ["anagrafica_impianti_attivi", "prezzo_alle_8"]
        .compactMap { URL(string: "https://www.mimit.gov.it/images/exportCSV/\($0).csv") }

    /// Regel 1 is de datum van de uittrek, regel 2 de kopregel.
    static func rows(_ data: Data, header: String) throws -> ArraySlice<Substring> {
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard lines.count > 2, lines[1].hasPrefix(header) else { throw FuelError.unreadable }
        return lines.dropFirst(2)
    }

    static func stations(registry: Data, prices: Data, latitude: Double, longitude: Double, now: Date) throws -> [FuelStation] {
        struct Site { var name: String, address: String, latitude: Double, longitude: Double, distance: Double }
        var sites: [Substring: Site] = [:]
        for line in try rows(registry, header: "idImpianto|Gestore|Bandiera|") {
            // Een naam kan zelf een `|` bevatten. Tel adres en plek daarom vanaf het einde.
            let field = line.split(separator: "|", omittingEmptySubsequences: false)
            guard field.count >= 10, let lat = Double(field[field.count - 2]), let lon = Double(field[field.count - 1]) else { continue }
            let distance = FuelDate.kilometers(latitude, longitude, lat, lon)
            guard distance <= FuelSource.radiusKm else { continue }
            let brand = field[2].trimmingCharacters(in: .whitespaces)
            let own = field[4].trimmingCharacters(in: .whitespaces)
            let address = [field[field.count - 5], field[field.count - 4]]
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
            // "Pompe Bianche" betekent een station zonder merk.
            let name = brand.isEmpty || brand == "Pompe Bianche" ? (own.isEmpty ? "Tankstation" : own) : brand
            sites[field[0]] = Site(name: name, address: address, latitude: lat, longitude: lon, distance: distance)
        }

        let dates = FuelDate(format: "dd/MM/yyyy HH:mm:ss", zone: "Europe/Rome")
        var found: [Substring: (price: Double, isSelf: Bool, updated: Date)] = [:]
        for line in try rows(prices, header: "idImpianto|descCarburante|prezzo|isSelf|dtComu") {
            let field = line.split(separator: "|", omittingEmptySubsequences: false)
            guard field.count == 5, field[1] == "Benzina", sites[field[0]] != nil,
                  let price = Double(field[2]), let updated = dates.date(String(field[4])),
                  FuelAge.isRecent(updated, now: now) else { continue }
            let isSelf = field[3] == "1"
            // Zelf tanken gaat voor. Alleen zonder die prijs tonen we de bediende.
            if found[field[0]]?.isSelf == true, !isSelf { continue }
            found[field[0]] = (price, isSelf, updated)
        }

        return found.compactMap { id, entry in
            guard let site = sites[id] else { return nil }
            return FuelStation(
                id: "it-\(id)", name: site.name, address: site.address, latitude: site.latitude, longitude: site.longitude,
                distanceKm: site.distance, price: entry.price, isOpen: nil,
                product: entry.isSelf ? "Benzina, zelf tanken" : "Benzina, bediend", updatedAt: entry.updated
            )
        }
    }
}

private struct FuelDate {
    private let formatter = DateFormatter()

    init(format: String, zone: String) {
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.dateFormat = format
    }

    func date(_ text: String) -> Date? { formatter.date(from: text) }

    static func kilometers(_ latitude: Double, _ longitude: Double, _ toLatitude: Double, _ toLongitude: Double) -> Double {
        let from = GeoSample(time: .distantPast, latitude: latitude, longitude: longitude, accuracy: 0, speed: 0)
        let to = GeoSample(time: .distantPast, latitude: toLatitude, longitude: toLongitude, accuracy: 0, speed: 0)
        return from.meters(to: to) / 1000
    }
}

public enum FuelAge {
    /// Een oudere prijs zegt te weinig om als goedkoopste te tonen.
    public static let limit: TimeInterval = 14 * 86_400

    static func isRecent(_ updated: Date?, now: Date) -> Bool {
        updated.map { now.timeIntervalSince($0) <= limit } ?? false
    }

    /// Van vandaag: hoe oud. Van eerder: de datum erbij.
    public static func label(_ updated: Date, now: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let seconds = max(0, now.timeIntervalSince(updated))
        if seconds < 3600 { return "prijs \(Int(seconds / 60)) min oud" }
        if calendar.isDate(updated, inSameDayAs: now) { return "prijs \(Int(seconds / 3600)) uur oud" }
        return "prijs van \(Dutch.format(updated, "d MMM", timeZone))"
    }
}

/// De uitkomst van alle bronnen samen.
public struct FuelReply: Sendable {
    /// Gerangschikt, goedkoopste eerst.
    public var stations: [FuelStation]
    /// Alleen de bronnen die antwoord gaven.
    public var sources: [FuelSource]
    public var problems: [String]

    /// Vraagt alle bronnen tegelijk. Mislukt er een, dan blijven de andere gewoon staan.
    public static func gather(_ sources: [FuelSource],
                              load: @escaping @Sendable (FuelSource) async throws -> [FuelStation]) async -> FuelReply {
        let answers = await withTaskGroup(of: (Int, Result<[FuelStation], any Error>).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask {
                    do { return (index, .success(try await load(source))) } catch { return (index, .failure(error)) }
                }
            }
            var answers: [(Int, Result<[FuelStation], any Error>)] = []
            for await answer in group { answers.append(answer) }
            return answers.sorted { $0.0 < $1.0 }
        }
        var found: [FuelStation] = [], used: [FuelSource] = [], problems: [String] = []
        for (index, answer) in answers {
            let source = sources[index]
            switch answer {
            case .success(let stations):
                found += stations
                used.append(source)
            case .failure(FuelError.missingKey):
                problems.append("Voor Duitse prijzen is een Tankerkönig-sleutel nodig. Die vul je in bij Instellingen.")
            case .failure(FuelError.refused(let reason)):
                problems.append("Tankerkönig weigert de aanvraag: \(reason)")
            case .failure:
                problems.append("\(source.adjective) prijzen ophalen lukt nu niet.")
            }
        }
        return FuelReply(stations: FuelSource.ranked(found), sources: used, problems: problems)
    }
}
