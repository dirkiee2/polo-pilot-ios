import Foundation
import Observation
import PoloCore
import UserNotifications

/// De parkeerplek in `parkeren.json` met een foto ernaast. Tijdelijk, dus niet in de back-up.
@MainActor
@Observable
final class ParkingController {
    private(set) var current: Parking?
    var problem: String?

    private let folder: URL
    private var file: URL { folder.appending(path: "parkeren.json") }
    /// Voor tests te vervangen.
    @ObservationIgnored var plan: ([Parking.Reminder]) -> Void = { ParkingController.schedule($0) }

    init(folder: URL) {
        self.folder = folder
        reload()
    }

    /// Vlak na een herstart van de iPhone is het bestand nog niet leesbaar. Later lukt het wel.
    func reload() {
        guard current == nil, let data = try? Data(contentsOf: file) else { return }
        current = try? JSONDecoder().decode(Parking.self, from: data)
    }

    func photo() -> Data? {
        current?.photoFile.flatMap { try? Data(contentsOf: folder.appending(path: $0)) }
    }

    /// Bij het afronden van een rit. Zonder plek op de kaart verandert er niets.
    func tripEnded(_ trip: Trip) {
        guard let parking = Parking(trip: trip) else { return }
        let oldPhoto = current?.photoFile
        guard save(parking) else { return }
        delete(photo: oldPhoto)
    }

    @discardableResult
    func save(_ parking: Parking) -> Bool {
        guard parking != current else { return true }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(parking).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            problem = "Opslaan lukt niet. Controleer de vrije ruimte op je iPhone."
            return false
        }
        let timeChanged = parking.expiresAt != current?.expiresAt
        current = parking
        if timeChanged { plan(parking.reminders(after: Date())) }
        return true
    }

    /// Vervangt de foto, of haalt hem weg met `nil`. Eerst de nieuwe bewaren, dan pas de oude wissen.
    @discardableResult
    func setPhoto(_ data: Data?) -> Bool {
        guard var parking = current else { return false }
        let old = parking.photoFile
        parking.photoFile = data.map { _ in "parkeren-\(UUID().uuidString).jpg" }
        if let data, let name = parking.photoFile {
            do {
                try data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                problem = "De foto bewaren lukt niet. Controleer de vrije ruimte op je iPhone."
                return false
            }
        }
        guard save(parking) else {
            delete(photo: parking.photoFile)
            return false
        }
        delete(photo: old)
        return true
    }

    /// Ook bij het starten van een nieuwe rit.
    func clear() {
        reload()
        let photo = current?.photoFile
        try? FileManager.default.removeItem(at: file)
        delete(photo: photo)
        current = nil
        plan([])
    }

    private func delete(photo name: String?) {
        guard let name, TripStore.isSafe(documentName: name) else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: name))
    }

    /// Vervangt alle geplande parkeermeldingen.
    private static func schedule(_ reminders: [Parking.Reminder]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Parking.reminderIDs)
        if reminders.isEmpty { center.removeDeliveredNotifications(withIdentifiers: Parking.reminderIDs) }
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, reminder.date.timeIntervalSinceNow), repeats: false)
            center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
    }

    #if DEBUG
    func loadDemo(_ demo: Parking?) { current = demo }
    #endif
}
