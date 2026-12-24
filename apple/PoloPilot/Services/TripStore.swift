import Foundation
import PoloCore

/// Bewaart de lopende rit en de rittenregistratie als bestanden op de iPhone.
struct TripStore {
    let folder: URL

    static let standard = TripStore(folder: URL.applicationSupportDirectory.appending(path: "PoloPilot"))

    private var activeFile: URL { folder.appending(path: "lopend.json") }
    private var tripsFile: URL { folder.appending(path: "ritten.json") }
    private var refuelsFile: URL { folder.appending(path: "tankbeurten.json") }
    private func routeFile(_ id: UUID) -> URL { folder.appending(path: "routes/\(id.uuidString).csv") }

    func loadActive() throws -> ActiveTrip? { try load(ActiveTrip.self, from: activeFile) }
    func loadTrips() throws -> [Trip] { try load([Trip].self, from: tripsFile) ?? [] }

    func save(active: ActiveTrip?) throws {
        if let active {
            try write(active, to: activeFile)
        } else if FileManager.default.fileExists(atPath: activeFile.path) {
            try FileManager.default.removeItem(at: activeFile)
        }
    }

    func save(trips: [Trip]) throws { try write(trips, to: tripsFile) }

    func loadRefuels() throws -> [Refuel] { try load([Refuel].self, from: refuelsFile) ?? [] }
    func save(refuels: [Refuel]) throws { try write(refuels, to: refuelsFile) }

    // Niet in de back-up: wat je verwijdert, gaat niet mee.
    private var deletedFile: URL { folder.appending(path: "verwijderd.json") }

    func loadDeleted() throws -> [DeletedTrip] { try load([DeletedTrip].self, from: deletedFile) ?? [] }
    func save(deleted: [DeletedTrip]) throws { try write(deleted, to: deletedFile) }

    private var placesFile: URL { folder.appending(path: "plekken.json") }

    func loadPlaces() throws -> [KnownPlace] { try load([KnownPlace].self, from: placesFile) ?? [] }
    func save(places: [KnownPlace]) throws { try write(places, to: placesFile) }

    private var journeysFile: URL { folder.appending(path: "reizen.json") }

    func loadJourneys() throws -> [Journey] { try load([Journey].self, from: journeysFile) ?? [] }
    func save(journeys: [Journey]) throws { try write(journeys, to: journeysFile) }

    private var carFile: URL { folder.appending(path: "auto.json") }
    private var photoFile: URL { folder.appending(path: "auto.png") }

    func loadCar() throws -> Car? { try load(Car.self, from: carFile) }
    func save(car: Car) throws { try write(car, to: carFile) }
    func loadPhoto() -> Data? { try? Data(contentsOf: photoFile) }

    func save(photo: Data?) throws {
        if let photo {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try photo.write(to: photoFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else if FileManager.default.fileExists(atPath: photoFile.path) {
            try FileManager.default.removeItem(at: photoFile)
        }
    }

    // MARK: - Volkswagen

    private var portalFile: URL { folder.appending(path: "volkswagen.json") }

    // Niet in de back-up: deze gegevens kun je opnieuw bij Volkswagen downloaden.
    func loadPortalFields() throws -> [PortalField] { try load([PortalField].self, from: portalFile) ?? [] }
    func save(portalFields: [PortalField]) throws { try write(portalFields, to: portalFile) }

    func deletePortalFields() throws {
        if FileManager.default.fileExists(atPath: portalFile.path) { try FileManager.default.removeItem(at: portalFile) }
    }

    // MARK: - Garage

    private var garageFile: URL { folder.appending(path: "garage.json") }
    func documentURL(_ name: String) -> URL { folder.appending(path: "documenten/\(name)") }

    func loadGarage() throws -> GarageData { try load(GarageData.self, from: garageFile) ?? GarageData() }
    func save(garage: GarageData) throws { try write(garage, to: garageFile) }

    /// Een naam uit een back-up mag nooit buiten de map schrijven.
    static func isSafe(documentName name: String) -> Bool { !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") }

    /// Documenten zijn gevoelig: alleen leesbaar terwijl de iPhone ontgrendeld is.
    func save(document data: Data, name: String) throws {
        let file = documentURL(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
    }

    func deleteDocument(_ name: String) {
        guard Self.isSafe(documentName: name) else { return }
        try? FileManager.default.removeItem(at: documentURL(name))
    }

    // MARK: - Back-up

    /// Leest de routes en de foto erbij. Lukt dat lezen niet, dan is er geen halve back-up maar een fout.
    func backup(trips: [Trip], refuels: [Refuel], car: Car?, places: [KnownPlace] = [],
                garage: GarageData = GarageData(), cached: [String: Data] = [:], journeys: [Journey] = [],
                at date: Date) throws -> Backup {
        var routes: [String: String] = [:]
        for trip in trips {
            let file = routeFile(trip.id)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            // Een kapot teken mag de rest niet tegenhouden. Bij het teruglezen vervalt alleen die regel.
            routes[trip.id.uuidString] = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        }
        let photo = FileManager.default.fileExists(atPath: photoFile.path) ? try Data(contentsOf: photoFile) : nil
        // Een bijlage verandert nooit, dus wat al in de vorige back-up staat hoeft niet opnieuw gelezen.
        // Dat moet ook: op de achtergrond is een vergrendeld document niet te lezen.
        var documents: [String: Data] = [:]
        for name in garage.attachmentNames where Self.isSafe(documentName: name) {
            if let data = cached[name] {
                documents[name] = data
            } else if FileManager.default.fileExists(atPath: documentURL(name).path) {
                documents[name] = try Data(contentsOf: documentURL(name))
            }
        }
        return Backup(createdAt: date, trips: trips, refuels: refuels, car: car, routes: routes, photo: photo, places: places,
                      garage: garage.isEmpty ? nil : garage, documents: documents.isEmpty ? nil : documents,
                      journeys: journeys.isEmpty ? nil : journeys)
    }

    /// Volgorde: eerst alles wat bij een rit hoort, als laatste de ritten zelf.
    /// Breekt het halverwege af, dan vult nog eens terugzetten de rest aan.
    func save(restore: Backup.Restore, photo: Data?) throws {
        for (id, text) in restore.routes {
            let file = routeFile(id)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        if let photo, !FileManager.default.fileExists(atPath: photoFile.path) { try save(photo: photo) }
        try save(refuels: restore.refuels)
        try save(car: restore.car)
        try save(places: restore.places)
        try save(journeys: restore.journeys)
        try save(trips: restore.trips)
    }

    // MARK: - Route

    func existingRoutes() -> Set<UUID> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "routes").path)) ?? []
        return Set(files.compactMap { UUID(uuidString: String($0.prefix(36))) })
    }

    /// Vult het routebestand aan. Alleen het nieuwe stuk wordt geschreven.
    func append(route points: [RoutePoint], to id: UUID) throws {
        guard !points.isEmpty else { return }
        let file = routeFile(id), data = Data(Route.text(for: points).utf8)
        guard FileManager.default.fileExists(atPath: file.path) else {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: [.completeFileProtectionUntilFirstUserAuthentication])
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    func loadRoute(_ id: UUID) -> Route {
        Route(text: (try? String(contentsOf: routeFile(id), encoding: .utf8)) ?? "")
    }

    func deleteRoute(_ id: UUID) { try? FileManager.default.removeItem(at: routeFile(id)) }

    /// De ruwe tekst, leeg als er geen route is. Een bestand dat er wel is maar niet te lezen is, geeft een fout.
    func routeText(_ id: UUID) throws -> String {
        let file = routeFile(id)
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        return String(decoding: try Data(contentsOf: file), as: UTF8.self)
    }

    /// Vervangt de hele route in één keer.
    func save(routeText: String, for id: UUID) throws {
        let file = routeFile(id)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(routeText.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func write<T: Encodable>(_ value: T, to file: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Leesbaar en schrijfbaar bij een vergrendeld scherm, want de rit loopt dan gewoon door.
        try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func load<T: Decodable>(_ type: T.Type, from file: URL) throws -> T? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let data = try Data(contentsOf: file)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            // Zet een onleesbaar bestand apart, zodat een volgende opslag het nooit overschrijft.
            let name = file.deletingPathExtension().lastPathComponent + "-onleesbaar-\(Int(Date().timeIntervalSince1970)).json"
            try FileManager.default.moveItem(at: file, to: folder.appending(path: name))
            throw error
        }
    }
}
