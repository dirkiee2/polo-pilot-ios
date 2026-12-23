import Foundation
import PoloCore

/// Bewaart de lopende rit en de rittenregistratie als bestanden op de iPhone.
struct TripStore {
    let folder: URL

    static let standard = TripStore(folder: URL.applicationSupportDirectory.appending(path: "PoloPilot"))

    private var activeFile: URL { folder.appending(path: "lopend.json") }
    private var tripsFile: URL { folder.appending(path: "ritten.json") }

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
