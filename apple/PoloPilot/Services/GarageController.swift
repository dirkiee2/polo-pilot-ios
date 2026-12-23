import Foundation
import Observation
import PoloCore
import UIKit

/// Een gekozen foto of PDF die nog niet is bewaard.
struct PendingAttachment: Identifiable {
    var data: Data
    var fileName: String
    var id: String { fileName }
}

enum Attachments {
    static let maxPDFBytes = 15 * 1024 * 1024

    enum Failure: Error { case tooLarge }

    /// Verkleind tot hooguit 2000 punten aan de lange kant. `nil` als het geen foto is.
    static func photo(_ data: Data) -> PendingAttachment? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, 2000 / max(image.size.width * image.scale, image.size.height * image.scale))
        let size = CGSize(width: image.size.width * image.scale * scale, height: image.size.height * image.scale * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return PendingAttachment(data: jpeg, fileName: UUID().uuidString + ".jpg")
    }

    /// Een PDF van buiten de app. Te groot wordt niet eens gelezen.
    static func pdf(_ url: URL) throws -> PendingAttachment {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxPDFBytes else { throw Failure.tooLarge }
        return PendingAttachment(data: try Data(contentsOf: url), fileName: UUID().uuidString + ".pdf")
    }
}

/// Onderhoud, uitgaven en handschoenenkastje, met hun bijlagen.
@MainActor
@Observable
final class GarageController {
    private(set) var data = GarageData() { didSet { if data != oldValue { onChange() } } }
    var problem: String?
    /// Het bestand was niet te lezen. Tot dat wel lukt, wordt er niets overschreven.
    private(set) var needsReload = false

    @ObservationIgnored var onChange: @MainActor () -> Void = {}
    @ObservationIgnored let store: TripStore
    @ObservationIgnored private let logbook: Logbook

    init(store: TripStore, logbook: Logbook) {
        self.store = store
        self.logbook = logbook
        load()
    }

    private func load() {
        do {
            data = try store.loadGarage()
        } catch {
            problem = "De gegevens van de garage zijn onleesbaar. Het bestand is apart bewaard."
            // Een onleesbare inhoud is al apart gezet. Elke andere fout kan later wel lukken.
            if !(error is DecodingError) { needsReload = true }
            logbook.log("leesfout garage", code: (error as NSError).code)
        }
    }

    func reloadIfNeeded() {
        guard needsReload else { return }
        needsReload = false
        problem = nil
        load()
    }

    func url(of fileName: String) -> URL { store.documentURL(fileName) }

    // MARK: - Onderhoud en uitgaven

    /// `added` zijn de nieuwe bijlagen. Bijlagen die niet meer bij de beurt horen, verdwijnen na het bewaren.
    @discardableResult
    func save(_ entry: MaintenanceEntry, adding added: [PendingAttachment] = []) -> Bool {
        var new = data
        let previous = new.entries.first { $0.id == entry.id }?.attachments ?? []
        new.entries = (new.entries.filter { $0.id != entry.id } + [entry]).sorted { $0.date > $1.date }
        guard replace(new, adding: added.filter { entry.attachments.contains($0.fileName) }) else { return false }
        for name in previous where !entry.attachments.contains(name) { store.deleteDocument(name) }
        return true
    }

    func delete(_ entry: MaintenanceEntry) {
        var new = data
        new.entries.removeAll { $0.id == entry.id }
        if replace(new) { entry.attachments.forEach(store.deleteDocument) }
    }

    @discardableResult
    func save(_ expense: Expense) -> Bool {
        var new = data
        new.expenses = (new.expenses.filter { $0.id != expense.id } + [expense]).sorted { $0.date > $1.date }
        return replace(new)
    }

    func delete(_ expense: Expense) {
        var new = data
        new.expenses.removeAll { $0.id == expense.id }
        replace(new)
    }

    // MARK: - Handschoenenkastje

    @discardableResult
    func save(_ glovebox: Glovebox) -> Bool {
        var new = data
        new.glovebox = glovebox
        return replace(new)
    }

    @discardableResult
    func addDocument(_ attachment: PendingAttachment, name: String) -> Bool {
        var new = data
        new.glovebox.documents.append(Glovebox.Document(name: name, fileName: attachment.fileName))
        return replace(new, adding: [attachment])
    }

    func delete(_ document: Glovebox.Document) {
        var new = data
        new.glovebox.documents.removeAll { $0.id == document.id }
        if replace(new) { store.deleteDocument(document.fileName) }
    }

    // MARK: - Terugzetten

    func newItems(in backup: Backup) -> Int {
        func count(_ data: GarageData) -> Int { data.entries.count + data.expenses.count + data.glovebox.documents.count }
        return backup.garage.map { count(data.merged(with: $0)) - count(data) } ?? 0
    }

    /// Samenvoegen op id: wat er al staat, blijft. Ook bestaande bijlagen worden niet overschreven.
    func restore(_ backup: Backup) -> Bool {
        guard let other = backup.garage else { return true }
        let merged = data.merged(with: other)
        let missing = merged.attachmentNames.compactMap { name -> PendingAttachment? in
            guard TripStore.isSafe(documentName: name), !FileManager.default.fileExists(atPath: store.documentURL(name).path),
                  let content = backup.documents?[name] else { return nil }
            return PendingAttachment(data: content, fileName: name)
        }
        return replace(merged, adding: missing)
    }

    /// Eerst de bijlagen, dan het overzicht, en pas daarna wijzigt de app zelf.
    @discardableResult
    private func replace(_ new: GarageData, adding attachments: [PendingAttachment] = []) -> Bool {
        guard !needsReload else {
            problem = "Je gegevens zijn nog niet geladen. Sluit de app en open hem opnieuw."
            return false
        }
        do {
            for attachment in attachments { try store.save(document: attachment.data, name: attachment.fileName) }
            try store.save(garage: new)
            data = new
            return true
        } catch {
            logbook.log("opslagfout garage", code: (error as NSError).code)
            problem = "Opslaan lukt niet. Controleer de vrije ruimte op je iPhone."
            return false
        }
    }

    #if DEBUG
    func loadDemo(_ demo: GarageData) { data = demo }
    #endif
}
