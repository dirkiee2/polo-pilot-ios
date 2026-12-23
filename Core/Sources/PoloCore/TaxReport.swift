import Foundation

/// Rittenregistratie over een periode, met de gegevens die de Belastingdienst vraagt.
/// Bron: belastingdienst.nl, "Hoe houd ik een sluitende rittenregistratie bij?".
public struct TaxReport: Equatable, Sendable {
    public struct Vehicle: Equatable, Sendable {
        public var brand: String
        public var model: String
        public var plate: String
        public var availableFrom: Date?
        public var availableUntil: Date?

        public init(brand: String, model: String, plate: String, availableFrom: Date? = nil, availableUntil: Date? = nil) {
            self.brand = brand
            self.model = model
            self.plate = plate
            self.availableFrom = availableFrom
            self.availableUntil = availableUntil
        }
    }

    public var vehicle: Vehicle
    public var interval: DateInterval
    /// Oudste eerst. Een rit telt mee in de periode waarin hij begon.
    public var trips: [Trip]
    /// Gaten en overlappingen in de kilometerstanden in deze periode.
    public var issues: [OdometerIssue]

    public init(trips all: [Trip], vehicle: Vehicle, interval: DateInterval) {
        func inside(_ date: Date) -> Bool { interval.start <= date && date < interval.end }
        self.vehicle = vehicle
        self.interval = interval
        trips = all.filter { inside($0.startedAt) }.sorted { $0.startedAt < $1.startedAt }
        // Over alle ritten rekenen: een gat kan beginnen voor de periode.
        issues = OdometerCheck.issues(trips: all).filter { inside($0.toDate) }.reversed()
    }

    public var businessKm: Double { trips.reduce(0) { $0 + $1.businessKm } }
    public var personalKm: Double { trips.reduce(0) { $0 + $1.personalKm } }
    public var totalKm: Double { trips.reduce(0) { $0 + $1.distanceKm } }
    public var detourKm: Double { trips.filter { $0.purpose == .business }.reduce(0) { $0 + ($1.privateDetourKm ?? 0) } }
    /// Ritten zonder beide kilometerstanden: hun afstand is een schatting of zelf ingevuld.
    public var tripsWithoutOdometer: Int { trips.filter { $0.odometerKm == nil }.count }

    public var missingVehicle: [String] {
        var result: [String] = []
        if vehicle.brand.isEmpty { result.append("merk") }
        if vehicle.model.isEmpty { result.append("type") }
        if vehicle.plate.isEmpty { result.append("kenteken") }
        if vehicle.availableFrom == nil { result.append("begin van de periode van beschikking") }
        return result
    }

    /// Van een privérit zijn alleen de standen en de soort verplicht.
    public static func missingFields(_ trip: Trip) -> [String] {
        var result: [String] = []
        if trip.startOdometer == nil { result.append("beginstand") }
        if trip.endOdometer == nil { result.append("eindstand") }
        if trip.purpose == .business {
            if (trip.start?.address ?? "").isEmpty { result.append("vertrekadres") }
            if (trip.end?.address ?? "").isEmpty { result.append("aankomstadres") }
        }
        if trip.needsReview { result.append("soort niet nagekeken") }
        return result
    }

    public var incompleteTrips: [Trip] { trips.filter { !Self.missingFields($0).isEmpty } }

    // MARK: - Regels en CSV

    /// Kolommen van het rapport. Een `*` bij de kilometers betekent: niet van de kilometerteller.
    public static let header = [
        "Datum", "Tijd", "Beginstand", "Eindstand", "Vertrekadres", "Aankomstadres",
        "Soort", "Km", "Privé omgereden km", "Afwijkende route", "Doel of notitie",
    ]

    public static func cells(_ trip: Trip, timeZone: TimeZone = .current) -> [String] {
        let end = trip.endedAt.map { "–" + Dutch.clock($0, timeZone: timeZone) } ?? ""
        return [
            Dutch.format(trip.startedAt, "dd-MM-yyyy", timeZone),
            Dutch.clock(trip.startedAt, timeZone: timeZone) + end,
            trip.startOdometer.map(String.init) ?? "onbekend",
            trip.endOdometer.map(String.init) ?? "onbekend",
            trip.start.map(TripExport.text) ?? "onbekend",
            trip.end.map(TripExport.text) ?? "onbekend",
            trip.purpose.label,
            TripExport.plain(trip.distanceKm, 1) + (trip.odometerKm == nil ? "*" : ""),
            trip.privateDetourKm.map { TripExport.plain($0, 1) } ?? "",
            trip.deviatingRoute ?? "",
            trip.note,
        ]
    }

    /// Voertuiggegevens, een lege regel en dan de ritten.
    public func csv(timeZone: TimeZone = .current) -> String {
        func day(_ date: Date?) -> String { date.map { Dutch.format($0, "dd-MM-yyyy", timeZone) } ?? "onbekend" }
        var rows = [
            ["Merk", vehicle.brand.isEmpty ? "onbekend" : vehicle.brand],
            ["Type", vehicle.model.isEmpty ? "onbekend" : vehicle.model],
            ["Kenteken", vehicle.plate.isEmpty ? "onbekend" : vehicle.plate],
            ["Beschikking vanaf", day(vehicle.availableFrom)],
            ["Beschikking tot en met", vehicle.availableUntil.map { day($0) } ?? "loopt nog"],
            ["Periode", periodText(timeZone: timeZone)],
            ["Zakelijke km", TripExport.plain(businessKm, 1)],
            ["Privé km", TripExport.plain(personalKm, 1)],
            ["Waarvan privé omgereden", TripExport.plain(detourKm, 1)],
            [],
            Self.header + ["Bron kilometers"],
        ]
        rows += trips.map { trip in
            var cells = Self.cells(trip, timeZone: timeZone)
            // In een rekenblad geen sterretje: de bron staat in een eigen kolom.
            cells[7] = TripExport.plain(trip.distanceKm, 1)
            return cells + [trip.odometerKm != nil ? "kilometerteller" : trip.isManual ? "zelf ingevuld" : trip.hasGap ? "GPS, deels geschat" : "GPS"]
        }
        return TripExport.document(rows)
    }

    public func periodText(timeZone: TimeZone = .current) -> String {
        "\(Dutch.format(interval.start, "dd-MM-yyyy", timeZone)) tot en met \(Dutch.format(interval.end.addingTimeInterval(-1), "dd-MM-yyyy", timeZone))"
    }
}
