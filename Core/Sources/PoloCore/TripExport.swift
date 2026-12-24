import Foundation

/// Rittenregistratie als CSV voor Numbers en Excel met Nederlandse instellingen.
public enum TripExport {
    static let header = [
        "Datum", "Vertrek", "Aankomst", "Beginstand", "Eindstand", "Vertrekadres", "Aankomstadres",
        "Soort", "Kilometers", "Bron kilometers", "Rijtijd (min)", "Pauze (min)", "Liters (schatting)", "Kosten (schatting)", "Notitie",
        // Nieuwe kolommen altijd achteraan, zodat bestaande op hun plek blijven.
        "Privé omgereden km",
    ]

    public static func csv(_ trips: [Trip], timeZone: TimeZone = .current) -> String {
        let rows = trips.sorted { $0.startedAt < $1.startedAt }.map { trip -> [String] in
            let end = trip.endedAt ?? trip.startedAt
            return [
                Dutch.format(trip.startedAt, "yyyy-MM-dd", timeZone),
                Dutch.clock(trip.startedAt, timeZone: timeZone),
                trip.endedAt.map { Dutch.clock($0, timeZone: timeZone) } ?? "",
                trip.startOdometer.map(String.init) ?? "",
                trip.endOdometer.map(String.init) ?? "",
                trip.start.map(text) ?? "",
                trip.end.map(text) ?? "",
                trip.purpose.label,
                plain(trip.distanceKm, 1),
                trip.odometerKm != nil ? "kilometerteller" : trip.isManual ? "zelf ingevuld" : trip.hasGap ? "GPS, deels geschat" : "GPS",
                String(Int(trip.drivingSeconds(at: end) / 60)),
                String(Int(trip.breakSeconds / 60)),
                trip.liters.map { plain($0, 1) } ?? "",
                trip.fuelCost.map { plain($0, 2) } ?? "",
                trip.note,
                // Alleen wat bij een zakelijke rit als privé telt, net als in het rapport.
                trip.purpose == .business && trip.personalKm > 0 ? plain(trip.personalKm, 1) : "",
            ]
        }
        return document([header] + rows)
    }

    /// Tankbeurten als CSV, met het verbruik sinds de vorige volle tank.
    public static func csv(_ refuels: [Refuel], timeZone: TimeZone = .current) -> String {
        let usage = Dictionary(uniqueKeysWithValues: FuelLog.consumption(refuels).map { ($0.id, $0.per100) })
        let rows = refuels.sorted { $0.date < $1.date }.map { refuel -> [String] in
            [
                Dutch.format(refuel.date, "yyyy-MM-dd", timeZone), Dutch.clock(refuel.date, timeZone: timeZone), refuel.station,
                refuel.place?.address ?? "", refuel.odometer.map(String.init) ?? "", plain(refuel.liters, 2),
                refuel.total.map { plain($0, 2) } ?? "", refuel.pricePerLiter.map { plain($0, 3) } ?? "",
                refuel.isFull ? "ja" : "nee", usage[refuel.id].map { plain($0, 1) } ?? "",
            ]
        }
        let header = ["Datum", "Tijd", "Tankstation", "Adres", "Kilometerstand", "Liters", "Bedrag", "Literprijs", "Volle tank", "Verbruik (l/100 km)"]
        return document([header] + rows)
    }

    static func document(_ rows: [[String]]) -> String {
        "\u{FEFF}" + rows.map { $0.map(escape).joined(separator: ";") }.joined(separator: "\r\n") + "\r\n"
    }

    static func text(_ place: Place) -> String {
        place.address ?? (place.hasLocation
            ? String(format: "%.4f, %.4f", locale: Locale(identifier: "en_US_POSIX"), place.latitude, place.longitude) : "")
    }

    static func plain(_ value: Double, _ decimals: Int) -> String {
        Dutch.number(value, decimals: decimals).replacingOccurrences(of: ".", with: "")
    }

    private static func escape(_ field: String) -> String {
        // Een spreadsheet voert tekst die met = + - @ begint uit als formule.
        let safe = field.first.map { "=+-@".contains($0) } == true ? "'" + field : field
        guard safe.contains(where: { ";\"\r\n".contains($0) }) else { return safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
