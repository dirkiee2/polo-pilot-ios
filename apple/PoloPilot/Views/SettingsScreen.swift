import PoloCore
import SwiftUI
import UIKit

struct SettingsScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(Settings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    #if DEBUG
    @State private var showsPlaces = false
    @State private var showsGuide = false
    #endif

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
                    NavigationLink { AutomationGuide() } label: { Label("Ritten vanzelf", systemImage: "wand.and.sparkles") }
                } footer: {
                    Text("Start en stop je rit vanzelf met CarPlay.")
                }
                Section {
                    NavigationLink { PlacesScreen() } label: { Label("Vaste plekken", systemImage: "mappin.and.ellipse") }
                } footer: {
                    Text("Geef plekken zoals thuis en werk een naam.")
                }
                Section {
                    Picker("Thema", selection: $settings.theme) {
                        ForEach(AppTheme.allCases, id: \.self) { Text($0.label) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Uiterlijk")
                } footer: {
                    Text("Systeem volgt de instelling van je iPhone. CarPlay en de rit op je toegangsscherm blijven donker.")
                }
                Section {
                    Stepper("Pauze na \(Dutch.duration(Double(settings.breakMinutes) * 60))", value: $settings.breakMinutes, in: 30...180, step: 15)
                    Stepper("Reserve \(settings.reserveKm) km", value: $settings.reserveKm, in: 20...150, step: 10)
                } header: {
                    Text("Onderweg")
                } footer: {
                    Text("Geldt ook meteen voor de lopende rit.")
                }
                restartSection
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
                    Text("De sleutel is alleen nodig voor Duitsland en blijft in de sleutelhanger van deze iPhone. In Oostenrijk en Italië zie je altijd E5-benzine.")
                }
                Section {
                    NavigationLink { BackupScreen() } label: { Label("Back-up", systemImage: "externaldrive") }
                } footer: {
                    Text(controller.autoBackup.failure ?? "Bewaren, terugzetten en automatische back-up.")
                }
                Section {
                    Toggle("Bewaar de gereden route", isOn: $settings.recordsRoute)
                    Text("Ritten, routes en tankbeurten staan op deze iPhone, in je eigen reservekopie en in een back-up die je zelf maakt. Verwijder je een rit, dan verdwijnt de route ook. Kaarten, adressen en het tankstation komen van Apple.")
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Bereik is een schatting. Volg altijd het dashboard en de verkeersregels.")
                }
                Section {
                    ShareLink(item: controller.logbook.file) { Label("Logboek delen", systemImage: "doc.text") }
                } footer: {
                    Text("Technische meldingen met tijd, om een fout te onderzoeken. Er staan geen locaties of kenteken in.")
                }
            }
            .nightBackground()
            #if DEBUG
            .navigationDestination(isPresented: $showsPlaces) { PlacesScreen() }
            .onAppear { if Demo.screen == "plekken" { showsPlaces = true } }
            .navigationDestination(isPresented: $showsGuide) { AutomationGuide() }
            .onAppear { if Demo.screen == "instelhulp" { showsGuide = true } }
            #endif
            .navigationTitle("Instellingen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit", role: .close) { dismiss() } } }
            .onChange(of: settings.breakMinutes) { controller.applySettings() }
            .onChange(of: settings.reserveKm) { controller.applySettings() }
            .onChange(of: settings.theme) { controller.refreshWidget() }
        }
    }

    private var restartSection: some View {
        Section {
            if controller.wakesAfterRestart {
                Label("Locatie staat op Altijd", systemImage: "checkmark.circle.fill")
            } else if controller.canAskAlways {
                Button("Blijf opnemen na een herstart") { controller.requestAlways() }
            } else {
                Button("Open Instellingen") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("Na een herstart")
        } footer: {
            Text("Sluit iOS de app tijdens een rit, dan stopt de opname. Met locatie op Altijd kan iOS de app weer starten en loopt de rit door. De app gebruikt dit tijdens een rit, en zonder rit alleen als je ritten laat herkennen.")
        }
    }
}
