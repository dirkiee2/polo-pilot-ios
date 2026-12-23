import PhotosUI
import PoloCore
import SwiftUI

struct CarSettings: View {
    @Environment(TripController.self) private var controller
    @State private var car: Car
    @State private var tank: String
    @State private var service: String
    @State private var picked: PhotosPickerItem?
    @State private var isBusy = false
    @State private var message: String?

    init(car: Car) {
        _car = State(initialValue: car)
        _tank = State(initialValue: Dutch.number(car.tankLiters))
        _service = State(initialValue: car.serviceKm.map(String.init) ?? "")
    }

    var body: some View {
        Form {
            Section {
                CarView(photo: controller.carPhoto, isDriving: false).listRowBackground(Color.clear)
                PhotosPicker(selection: $picked, matching: .images) { Label("Kies een foto van je auto", systemImage: "photo") }
                if controller.carPhoto != nil {
                    Button("Gebruik de standaardauto", systemImage: "car.side") { controller.setCarPhoto(nil) }
                }
            } footer: {
                Text("Je iPhone knipt de auto zelf uit. Een foto schuin van voren werkt het best.\n\nStandaardauto: bewerking van [Volkswagen Polo VI (2021)](https://commons.wikimedia.org/wiki/File:Volkswagen_Polo_VI_\\(2021\\)_IMG_5700.jpg), foto van Alexander Migl, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).")
            }
            Section {
                TextField("Kenteken", text: $car.plate).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Haal gegevens op bij de RDW", systemImage: "arrow.down.circle") { Task { await lookUp() } }
                    .disabled(!LicensePlate.isValid(car.plate) || isBusy)
                if isBusy { ProgressView() }
                if let message { Text(message).font(.subheadline) }
            } header: {
                Text("Kenteken")
            } footer: {
                Text("Je kenteken blijft op deze iPhone. Het gaat alleen naar de RDW als je op de knop tikt.")
            }
            Section("Auto") {
                TextField("Naam", text: $car.name)
                NumberField(title: "Tankinhoud", text: $tank, unit: "l")
            }
            companySections
            Section {
                Toggle("APK-datum bekend", isOn: Binding(get: { car.inspectionDue != nil }, set: { car.inspectionDue = $0 ? car.inspectionDue ?? Date() : nil }))
                if let due = car.inspectionDue {
                    DatePicker("APK geldig tot", selection: Binding(get: { due }, set: { car.inspectionDue = $0 }), displayedComponents: .date)
                }
                NumberField(title: "Volgende beurt bij", text: $service, unit: "km", whole: true)
                Toggle("Datum volgende beurt bekend", isOn: Binding(get: { car.serviceDate != nil }, set: { car.serviceDate = $0 ? car.serviceDate ?? Date() : nil }))
                if let date = car.serviceDate {
                    DatePicker("Volgende beurt op", selection: Binding(get: { date }, set: { car.serviceDate = $0 }), displayedComponents: .date)
                }
            } header: {
                Text("Onderhoud")
            } footer: {
                Text("De volgende onderhoudsbeurt staat in je onderhoudsboekje of op het display van de auto.")
            }
        }
        .nightBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Mijn auto")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: car) { controller.save(car) }
        .onChange(of: tank) { if let liters = Dutch.decimal(tank), (10...150).contains(liters) { car.tankLiters = liters } }
        .onChange(of: service) { if service.isEmpty || Dutch.whole(service) != nil { car.serviceKm = Dutch.whole(service) } }
        .onChange(of: picked) { Task { await usePhoto() } }
    }

    @ViewBuilder private var companySections: some View {
        Section("Auto van de zaak") {
            Toggle("Auto van de zaak", isOn: $car.isCompanyCar)
        }
        if car.isCompanyCar {
            Section {
                Toggle("Bewaak 500 km privé per jaar", isOn: $car.tracksPersonalLimit)
                if car.tracksPersonalLimit {
                    date("Begin van beschikking bekend", "Beschikking vanaf", \.availableFrom)
                    date("Auto ingeleverd", "Beschikking tot en met", \.availableUntil)
                }
            } footer: {
                Text("Voor wie een Verklaring geen privégebruik auto heeft. Betaal je bijtelling, dan is dit niet nodig. Heb je de auto maar een deel van het jaar, dan is de grens lager. Kilometers met een andere auto van de zaak in hetzelfde jaar tellen ook mee, maar die kent de app niet. [Uitleg van de Belastingdienst](https://www.belastingdienst.nl/wps/wcm/connect/nl/personeel-en-loon/content/verklaring-geen-privegebruik-auto-500-privekilometers)")
            }
            Section {
                Toggle("Ik tank met een tankpas", isOn: $car.hasFuelCard)
            } footer: {
                Text("Brandstof telt dan niet als jouw kosten.")
            }
        }
    }

    @ViewBuilder
    private func date(_ toggle: String, _ title: String, _ path: WritableKeyPath<Car, Date?> & Sendable) -> some View {
        Toggle(toggle, isOn: Binding(get: { car[keyPath: path] != nil }, set: { car[keyPath: path] = $0 ? Date() : nil }))
        if let value = car[keyPath: path] {
            DatePicker(title, selection: Binding(get: { value }, set: { car[keyPath: path] = $0 }), displayedComponents: .date)
        }
    }

    private func lookUp() async {
        guard let url = VehicleRecord.url(plate: car.plate) else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            guard let record = try VehicleRecord.decode(data) else {
                message = "De RDW kent dit kenteken niet."
                return
            }
            car.plate = LicensePlate.formatted(car.plate)
            if let due = record.inspectionDue { car.inspectionDue = due }
            car.hasRecall = record.hasRecall
            message = "Gevonden: \([record.model, record.color].compactMap { $0 }.joined(separator: ", "))." + (record.hasRecall ? " Er staat een terugroepactie open." : "")
        } catch {
            message = "De RDW is nu niet bereikbaar. Probeer het later opnieuw."
        }
    }

    private func usePhoto() async {
        guard let picked else { return }
        isBusy = true
        defer {
            isBusy = false
            self.picked = nil
        }
        guard let data = try? await picked.loadTransferable(type: Data.self),
              let cutout = await Task.detached(operation: { CarPhoto.cutout(data) }).value else {
            message = "Op deze foto is geen auto te vinden. Probeer een foto waarop hij los van de achtergrond staat."
            return
        }
        message = nil
        controller.setCarPhoto(cutout)
    }
}
