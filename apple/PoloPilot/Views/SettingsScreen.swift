import PoloCore
import SwiftUI

struct SettingsScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(Settings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    NavigationLink { CarSettings(car: controller.car) } label: { Label("Mijn auto", systemImage: "car.side.fill") }
                } footer: {
                    Text("Kenteken, foto, tankinhoud en onderhoud.")
                }
                Section {
                    Stepper("Pauze na \(Dutch.duration(Double(settings.breakMinutes) * 60))", value: $settings.breakMinutes, in: 30...180, step: 15)
                    Stepper("Reserve \(settings.reserveKm) km", value: $settings.reserveKm, in: 20...150, step: 10)
                } header: {
                    Text("Onderweg")
                } footer: {
                    Text("Geldt ook meteen voor de lopende rit.")
                }
                Section {
                    Toggle("Spreek meldingen uit", isOn: $settings.speaks)
                    Button("Test de stem") { controller.testAnnouncement() }
                } header: {
                    Text("Geluid")
                } footer: {
                    Text("Test dit een keer in de geparkeerde auto, met CarPlay en muziek aan.")
                }
                Section {
                    Text("Open op je iPhone Instellingen › Algemeen › CarPlay, kies je auto en voeg bij Widgets de widget Rit toe.")
                    Text("Tijdens een rit verschijnt de stand vanzelf op het CarPlay-dashboard.")
                } header: {
                    Text("CarPlay")
                }
                Section {
                    Picker("Benzine", selection: $settings.grade) {
                        ForEach(FuelGrade.allCases, id: \.self) { Text($0.label) }
                    }
                    SecureField("Tankerkönig-sleutel", text: $settings.tankerkoenigKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Link("Vraag een gratis sleutel aan", destination: URL(string: "https://onboarding.tankerkoenig.de/")!)
                } header: {
                    Text("Tankprijzen")
                } footer: {
                    Text("De sleutel is alleen nodig voor Duitsland en blijft in de sleutelhanger van deze iPhone. Oostenrijk geeft alleen prijzen voor Super 95.")
                }
                BackupSection()
                Section {
                    Toggle("Bewaar de gereden route", isOn: $settings.recordsRoute)
                    Text("Ritten, routes en tankbeurten staan alleen op deze iPhone en in je eigen reservekopie. Verwijder je een rit, dan verdwijnt de route ook. Kaarten, adressen en het tankstation komen van Apple.")
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Bereik is een schatting. Volg altijd het dashboard en de verkeersregels.")
                }
            }
            .navigationTitle("Instellingen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit", role: .close) { dismiss() } } }
            .onChange(of: settings.breakMinutes) { controller.applySettings() }
            .onChange(of: settings.reserveKm) { controller.applySettings() }
        }
    }
}

private struct BackupSection: View {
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
            Text("Back-up")
        } footer: {
            Text("Hierin zitten je ritten, routes, tankbeurten en je auto met kenteken en foto. Een rit die nog loopt, zit er niet in. Bewaar het bestand zelf, bijvoorbeeld in Bestanden.")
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
