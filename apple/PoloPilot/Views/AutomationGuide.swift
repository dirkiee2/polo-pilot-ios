import PoloCore
import SwiftUI
import UIKit

/// Uitleg om ritten vanzelf te laten starten en stoppen. Automatiseringen kan alleen de gebruiker zelf aanmaken.
struct AutomationGuide: View {
    @Environment(TripController.self) private var controller
    @Environment(Settings.self) private var settings
    @Environment(\.openURL) private var openURL
    @State private var testResult: String?

    var body: some View {
        Form {
            Section {
                Text("Met twee automatiseringen in de app Opdrachten start en stopt je rit vanzelf. Een app mag die niet zelf aanmaken. Dat doe je één keer zelf.")
            }
            locationStep
            connectStep
            disconnectStep
            checkSection
            detectionSection
        }
        .nightBackground()
        .navigationTitle("Ritten vanzelf")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var locationStep: some View {
        Section {
            if controller.wakesAfterRestart {
                Label("Locatie staat op Altijd", systemImage: "checkmark.circle.fill")
            } else if controller.canAskAlways {
                Button("Zet locatie op Altijd") { controller.requestAlways() }
            } else {
                Button("Open Instellingen") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("1. Locatie op Altijd")
        } footer: {
            Text("Zonder Altijd mag iOS de GPS weigeren als de rit op de achtergrond start.")
        }
    }

    private var connectStep: some View {
        Section {
            Text("Open Opdrachten, ga naar Automatisering en tik op de plus.")
            Text("Kies CarPlay, dan Maakt verbinding en Voer direct uit.")
            Text("Kies de actie Start rit van Polo Pilot.")
        } header: {
            Text("2. CarPlay verbindt")
        }
    }

    private var disconnectStep: some View {
        Section {
            Text("Maak nog een automatisering voor CarPlay.")
            Text("Kies Verbreekt verbinding en Voer direct uit.")
            Text("Kies de actie Auto verlaten van Polo Pilot.")
            Button("Open Opdrachten", systemImage: "arrow.up.forward.app") {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            }
        } header: {
            Text("3. CarPlay verbroken")
        } footer: {
            Text("De rit gaat eerst op pauze. Na 30 minuten stilstand is hij klaar, met de tijd van aankomst. Zo knipt een tankstop je rit niet in tweeën.")
        }
    }

    private var checkSection: some View {
        Section {
            LabeledContent("Start rit", value: moment(settings.lastStartShortcut))
            LabeledContent("Auto verlaten", value: moment(settings.lastLeaveShortcut))
            Button("Test de melding") {
                Task {
                    testResult = await controller.testNotification()
                        ? "Je hoort nu een melding te zien."
                        : "Meldingen staan uit. Zet ze aan in Instellingen."
                }
            }
            if let testResult { Text(testResult) }
        } header: {
            Text("Werkt het?")
        } footer: {
            Text("Hier staat wanneer de opdrachten voor het laatst echt draaiden. Sinds iOS 26 melden sommige gebruikers dat CarPlay-automatiseringen niet altijd afgaan. Controleer dit de eerste weken.")
        }
    }

    private var detectionSection: some View {
        @Bindable var settings = settings
        return Section {
            Toggle("Herken ritten zonder CarPlay", isOn: $settings.detectsDrives)
                .disabled(!controller.wakesAfterRestart && !settings.detectsDrives)
                .onChange(of: settings.detectsDrives) { _, isOn in
                    controller.applyDriveDetection()
                    if isOn { Task { _ = await controller.testPermission() } }
                }
        } footer: {
            Text("Merkt de app dat je je flink verplaatst, dan vraagt hij of je rijdt. Hij start nooit zelf een rit, want je kunt ook in de trein zitten. Dit kan alleen met locatie op Altijd.")
        }
    }

    private func moment(_ date: Date?) -> String {
        date.map { "\(Dutch.day($0)) om \(Dutch.clock($0))" } ?? "Nog niet"
    }
}
