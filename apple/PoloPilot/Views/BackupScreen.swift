import PoloCore
import SwiftUI
import UniformTypeIdentifiers

struct BackupScreen: View {
    var body: some View {
        Form {
            AutoBackupSection()
            ManualBackupSection()
            RestoreSection()
        }
        .nightBackground()
        .navigationTitle("Back-up")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AutoBackupSection: View {
    @Environment(TripController.self) private var controller
    @State private var isChoosing = false

    var body: some View {
        let backup = controller.autoBackup
        Section {
            if let name = backup.folderName {
                LabeledContent("Map", value: name)
                LabeledContent("Laatste back-up", value: backup.lastSuccess.map { "\(Dutch.day($0)), \(Dutch.clock($0))" } ?? "Nog niet")
            }
            if let failure = backup.failure {
                Text(failure).foregroundStyle(Color.warning)
            }
            Button(backup.isOn ? "Kies een andere map" : "Kies een map") { isChoosing = true }
                .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { result in
                    if case .success(let folder) = result { Task { await backup.choose(folder) } }
                }
            if backup.isOn {
                Button("Stop automatische back-up", role: .destructive) { backup.stop() }
            }
        } header: {
            Text("Automatisch")
        } footer: {
            Text("Na een rit of tankbeurt bewaart de app een back-up in de map die je kiest, bijvoorbeeld in iCloud Drive. De vorige versie blijft ook staan. Het bestand bevat je ritten, routes, vaste plekken, kenteken en onderhoud, ook je documenten. Die zijn daarin niet beveiligd. Ook eerder ingevulde reizen en kosten blijven erin staan.")
        }
    }
}

private struct ManualBackupSection: View {
    @Environment(TripController.self) private var controller
    @State private var file: URL?
    @State private var isBusy = false
    @State private var failed = false

    var body: some View {
        Section {
            Button("Maak een back-up") { make() }
                .disabled(isBusy)
            if let file {
                ShareLink(item: file) { Label("Bewaar of deel het bestand", systemImage: "square.and.arrow.up") }
            }
            if failed {
                Text("De back-up maken lukt niet. Controleer de vrije ruimte op je iPhone.")
                    .foregroundStyle(Color.warning)
            }
        } header: {
            Text("Zelf bewaren")
        } footer: {
            Text("Hierin zitten je ritten, routes, tankbeurten, vaste plekken, je auto met kenteken en foto en je onderhoud met documenten. Ook eerder ingevulde reizen en kosten. Een rit die nog loopt, zit er niet in. Bewaar het bestand zelf, bijvoorbeeld in Bestanden.")
        }
    }

    private func make() {
        isBusy = true
        failed = false
        file = nil
        Task {
            do { file = try await controller.backupFile() } catch { failed = true }
            isBusy = false
        }
    }
}

private struct RestoreSection: View {
    private struct Found {
        var backup: Backup
        var restore: Backup.Restore
        var newGarageItems: Int
    }

    @Environment(TripController.self) private var controller
    @State private var isChoosing = false
    @State private var isBusy = false
    @State private var found: Found?
    @State private var isConfirming = false
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        Section {
            Button("Zet een back-up terug") { isChoosing = true }
                .disabled(isBusy)
                .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.json]) { result in
                    switch result {
                    case .success(let url): inspect(url)
                    case .failure: show("Dit bestand is niet te openen.", failed: true)
                    }
                }
            if let message {
                Text(message).foregroundStyle(failed ? Color.warning : .primary)
            }
        } header: {
            Text("Terugzetten")
        } footer: {
            Text("Alleen wat ontbreekt komt erbij. Wat al in de app staat, verandert niet.")
        }
        .alert("Back-up terugzetten?", isPresented: $isConfirming, presenting: found) { found in
            Button("Zet terug") { apply(found.backup) }
            Button("Annuleer", role: .cancel) {}
        } message: { found in
            Text(Self.summary(found.restore) + (found.newGarageItems == 0 ? "" : " Voor onderhoud, kosten en papieren: \(found.newGarageItems) erbij."))
        }
    }

    private func inspect(_ url: URL) {
        isBusy = true
        message = nil
        Task {
            do {
                let (backup, restore) = try await controller.inspect(backup: url)
                found = Found(backup: backup, restore: restore, newGarageItems: controller.garage.newItems(in: backup))
                isConfirming = true
            } catch BackupError.newerVersion {
                show("Deze back-up komt uit een nieuwere versie. Werk de app eerst bij.", failed: true)
            } catch BackupError.unreadable {
                show("Dit is geen leesbare back-up van Polo Pilot.", failed: true)
            } catch {
                show("Dit bestand is niet te openen.", failed: true)
            }
            isBusy = false
        }
    }

    private func apply(_ backup: Backup) {
        if controller.apply(backup) {
            show("De back-up is teruggezet.", failed: false)
        } else {
            show("Terugzetten lukt niet. Controleer de vrije ruimte op je iPhone en probeer het opnieuw.", failed: true)
        }
    }

    private func show(_ text: String, failed: Bool) {
        message = text
        self.failed = failed
    }

    private static func summary(_ restore: Backup.Restore) -> String {
        let trips = restore.newTrips == 1 ? "1 rit" : "\(restore.newTrips) ritten"
        let refuels = restore.newRefuels == 1 ? "1 tankbeurt" : "\(restore.newRefuels) tankbeurten"
        let present = restore.alreadyPresent == 1 ? "1 staat er al." : "\(restore.alreadyPresent) staan er al."
        let places = restore.newPlaces == 0 ? "" : restore.newPlaces == 1 ? " Ook 1 vaste plek." : " Ook \(restore.newPlaces) vaste plekken."
        let journeys = restore.newJourneys == 0 ? "" : restore.newJourneys == 1 ? " Ook 1 reis." : " Ook \(restore.newJourneys) reizen."
        return "\(trips) en \(refuels) erbij. \(present)\(places)\(journeys)"
    }
}
