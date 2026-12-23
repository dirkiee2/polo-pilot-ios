import Foundation
import Observation
import PoloCore
import UIKit

/// Schrijft na wijzigingen een back-up naar een map die de gebruiker zelf kiest, bijvoorbeeld in iCloud Drive.
/// Fouten blijven hier: een back-up mag de app of een rit nooit hinderen.
@MainActor
@Observable
final class AutoBackup {
    struct Content: Sendable {
        var trips: [Trip]
        var refuels: [Refuel]
        var car: Car
        var places: [KnownPlace]
        var garage = GarageData()
        var journeys: [Journey] = []
    }

    private(set) var folderName: String?
    private(set) var lastSuccess: Date?
    private(set) var failure: String?

    /// Wat er nu in de app staat. De lopende rit hoort er niet bij.
    @ObservationIgnored var content: @MainActor () -> Content? = { nil }
    @ObservationIgnored private let store: TripStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logbook: Logbook
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var queue: Task<Void, Never>?

    init(store: TripStore, defaults: UserDefaults, logbook: Logbook) {
        self.store = store
        self.defaults = defaults
        self.logbook = logbook
        folderName = defaults.string(forKey: "backupFolderName")
        lastSuccess = defaults.object(forKey: "backupDate") as? Date
        failure = defaults.string(forKey: "backupFailure")
    }

    var isOn: Bool { folderName != nil }

    func choose(_ folder: URL) async {
        do {
            let bookmark = try await Task.detached { try BackupFiles.adopt(folder) }.value
            let name = (try? folder.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? folder.lastPathComponent
            defaults.set(bookmark, forKey: "backupBookmark")
            defaults.set(name, forKey: "backupFolderName")
            defaults.removeObject(forKey: "backupDate")
            folderName = name
            lastSuccess = nil
            await write()
        } catch {
            report(error)
        }
    }

    func stop() {
        pending?.cancel()
        for key in ["backupBookmark", "backupFolderName", "backupDate", "backupFailure", "backupDirty"] {
            defaults.removeObject(forKey: key)
        }
        folderName = nil
        lastSuccess = nil
        failure = nil
    }

    /// Bundelt snelle wijzigingen: pas 10 seconden na de laatste wordt er geschreven.
    func schedule() {
        // Bij het inlezen van de bestanden is `content` nog leeg; dat is geen wijziging.
        guard isOn, content() != nil else { return }
        // Bewaard, zodat een wijziging na een crash of fout later alsnog meegaat.
        defaults.set(true, forKey: "backupDirty")
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            await self?.write()
        }
    }

    func retryIfNeeded() {
        if defaults.bool(forKey: "backupDirty") { schedule() }
    }

    /// Bij het naar de achtergrond gaan meteen schrijven, met wat extra tijd van iOS.
    func flush() {
        guard isOn, defaults.bool(forKey: "backupDirty") else { return }
        pending?.cancel()
        let time = BackgroundTime()
        Task {
            await write()
            time.end()
        }
    }

    /// Schrijfacties lopen na elkaar.
    func write() async {
        let previous = queue
        let task = Task {
            await previous?.value
            await writeNow()
        }
        queue = task
        await task.value
    }

    private func writeNow() async {
        guard let bookmark = defaults.data(forKey: "backupBookmark"), let snapshot = content() else { return }
        defaults.set(false, forKey: "backupDirty")
        let store = store
        do {
            let renewed = try await Task.detached { try BackupFiles.write(snapshot, store: store, bookmark: bookmark, at: Date()) }.value
            // Intussen gestopt of een andere map gekozen: die uitslag telt niet meer.
            guard defaults.data(forKey: "backupBookmark") == bookmark else { return }
            if let renewed { defaults.set(renewed, forKey: "backupBookmark") }
            lastSuccess = Date()
            failure = nil
            defaults.set(lastSuccess, forKey: "backupDate")
            defaults.removeObject(forKey: "backupFailure")
            logbook.log("automatische back-up gelukt")
        } catch {
            guard defaults.data(forKey: "backupBookmark") == bookmark else { return }
            defaults.set(true, forKey: "backupDirty")
            report(error)
        }
    }

    private func report(_ error: Error) {
        switch error {
        case BackupError.newerVersion:
            failure = "De back-up in deze map komt uit een nieuwere versie. Werk de app eerst bij."
        case BackupFiles.Refusal.wouldEmpty:
            failure = "Niet bijgewerkt: de back-up heeft ritten, tankbeurten of onderhoudsgegevens die de app nu niet heeft. De oude blijft bewaard."
        default:
            failure = "De back-up schrijven lukt niet. Kies de map opnieuw als dit zo blijft."
        }
        defaults.set(failure, forKey: "backupFailure")
        logbook.log("automatische back-up mislukt", code: (error as NSError).code)
    }
}

/// Bestandswerk buiten het hoofdscherm, altijd via `NSFileCoordinator` zodat iCloud Drive netjes meedoet.
enum BackupFiles {
    static let name = "PoloPilot-back-up.json"
    static let previousName = "PoloPilot-back-up-vorige.json"

    enum Refusal: Error { case wouldEmpty }

    /// Leest een gekozen bestand, ook van buiten de app.
    static func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try coordinatedRead(url)
    }

    /// Neemt een gekozen map in gebruik en geeft de bladwijzer terug.
    static func adopt(_ folder: URL) throws -> Data {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        let file = folder.appending(path: name)
        // Een back-up die er al staat, bijvoorbeeld van voor een herinstallatie, blijft apart bewaard.
        if FileManager.default.fileExists(atPath: file.path) {
            let kept = folder.appending(path: "PoloPilot-back-up-eerder-\(Int(Date().timeIntervalSince1970)).json")
            try coordinatedWrite(try coordinatedRead(file), to: kept)
        }
        return bookmark
    }

    /// Geeft een nieuwe bladwijzer terug als de oude verouderd was.
    static func write(_ content: AutoBackup.Content, store: TripStore, bookmark: Data, at date: Date) throws -> Data? {
        var isStale = false
        let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let renewed = isStale ? try? folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) : nil

        let file = folder.appending(path: name)
        var existing: Data?, old: Backup?
        if FileManager.default.fileExists(atPath: file.path) {
            let found = try coordinatedRead(file)
            existing = found
            do {
                old = try Backup.decode(found)
            } catch BackupError.unreadable {
                // Kapot bestand apart zetten. De vorige goede versie blijft staan.
                try coordinatedWrite(found, to: folder.appending(path: "PoloPilot-back-up-onleesbaar-\(Int(date.timeIntervalSince1970)).json"))
            }
        }
        if let old {
            guard !(content.trips.isEmpty && !old.trips.isEmpty), !(content.refuels.isEmpty && !old.refuels.isEmpty),
                  !(content.garage.isEmpty && old.garage != nil) else {
                throw Refusal.wouldEmpty
            }
        }
        let data = try store.backup(trips: content.trips, refuels: content.refuels, car: content.car, places: content.places,
                                    garage: content.garage, cached: old?.documents ?? [:], journeys: content.journeys,
                                    at: date).encoded()
        // Zonder wijziging blijft de vorige versie de echte vorige.
        if let existing, let old, old.trips != content.trips || old.refuels != content.refuels || old.car != content.car
            || (old.places ?? []) != content.places || (old.garage ?? GarageData()) != content.garage
            || (old.journeys ?? []) != content.journeys {
            try coordinatedWrite(existing, to: folder.appending(path: previousName))
        }
        try coordinatedWrite(data, to: file)
        return renewed
    }

    private static func coordinatedRead(_ url: URL) throws -> Data {
        var failure: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &failure) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let failure { throw failure }
        return try result.get()
    }

    private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var failure: NSError?
        var result: Result<Void, Error> = .failure(CocoaError(.fileWriteUnknown))
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { url in
            result = Result { try data.write(to: url, options: .atomic) }
        }
        if let failure { throw failure }
        try result.get()
    }
}

/// Vraagt iOS om even door te mogen werken en geeft die tijd precies één keer terug.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "back-up") { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
