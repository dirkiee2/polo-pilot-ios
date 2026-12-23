import PoloCore
import SwiftUI

/// Alles voor een lange reis: tankprijzen, omrijden, de checklist en de instellingen voor onderweg.
struct TravelScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(FuelService.self) private var fuel
    @Environment(Settings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var calculator = DetourInput()
    @State private var showsMap = false
    #if DEBUG
    @State private var showsChecklist = false
    #endif

    var body: some View {
        NavigationStack {
            List {
                prices
                DetourSection(input: $calculator, usesFactory: ownConsumption == nil && controller.car.factory != nil)
                Section {
                    NavigationLink { ChecklistScreen() } label: { Label("Reischecklist", systemImage: "checklist") }
                } footer: {
                    Text("Wat je per land nodig hebt.")
                }
                roadSettings
                priceSettings
            }
            .nightBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Op reis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit", role: .close) { dismiss() } } }
            .onChange(of: settings.breakMinutes) { controller.applySettings() }
            .onChange(of: settings.reserveKm) { controller.applySettings() }
            #if DEBUG
            .navigationDestination(isPresented: $showsChecklist) { ChecklistScreen() }
            #endif
        }
        .onAppear {
            calculator.prefill(consumption: ownConsumption ?? controller.car.factory,
                               liters: CarEstimate.litersToFill(fuel: controller.fuelEstimate, tankLiters: controller.car.tankLiters))
        }
        #if DEBUG
        .onAppear {
            switch Demo.screen {
            case "checklist": showsChecklist = true
            case "opreis": fuel.loadDemo(Demo.stations)
            case "opreis-kaart":
                fuel.loadDemo(Demo.borderStations, sources: [.austria, .italy])
                showsMap = true
            default: return
            }
            calculator = DetourInput(route: "1,899", detour: "1,749", liters: "30", km: "6", minutes: "9", consumption: "6,0",
                                     typedLiters: true, typedConsumption: true)
        }
        #endif
    }

    private var prices: some View {
        Section {
            Button {
                Task { await fuel.refresh(using: controller) }
            } label: {
                HStack {
                    Label("Zoek prijzen in de buurt", systemImage: "location.magnifyingglass").font(.headline)
                    Spacer()
                    if fuel.isLoading { ProgressView() }
                }
            }
            .disabled(fuel.isLoading)
            if let message = fuel.message { Text(message).font(.subheadline) }
            stationResults
        } header: {
            Text("Tankprijzen")
        } footer: {
            PriceFooter(fetchedAt: fuel.fetchedAt, sources: fuel.sources)
        }
    }

    private var roadSettings: some View {
        @Bindable var settings = settings
        return Section {
            Stepper("Pauze na \(Dutch.duration(Double(settings.breakMinutes) * 60))", value: $settings.breakMinutes, in: 30...180, step: 15)
            Stepper("Reserve \(settings.reserveKm) km", value: $settings.reserveKm, in: 20...150, step: 10)
        } header: {
            Text("Onderweg")
        } footer: {
            Text("Geldt ook meteen voor de lopende rit.")
        }
    }

    private var priceSettings: some View {
        @Bindable var settings = settings
        return Section {
            Picker("Benzine", selection: $settings.grade) {
                ForEach(FuelGrade.allCases, id: \.self) { Text($0.label) }
            }
            SecureField("Tankerkönig-sleutel", text: $settings.tankerkoenigKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Link("Vraag een gratis sleutel aan", destination: URL(string: "https://onboarding.tankerkoenig.de/")!)
        } header: {
            Text("Benzine")
        } footer: {
            Text("De sleutel is alleen nodig voor Duitsland en blijft in de sleutelhanger van deze iPhone. Oostenrijk toont altijd Super 95, dat is meestal E10. Italië toont altijd Benzina (E5).")
        }
    }

    @ViewBuilder private var stationResults: some View {
        let shown = Array(fuel.stations.prefix(12))
        if !shown.isEmpty {
            Picker("Weergave", selection: $showsMap) {
                Text("Lijst").tag(false)
                Text("Kaart").tag(true)
            }
            .pickerStyle(.segmented)
            if showsMap {
                // Nieuwe prijzen: de kaart zoomt opnieuw.
                FuelMap(stations: shown, use: { use($0) }).id(fuel.fetchedAt).listRowInsets(EdgeInsets())
            } else {
                ForEach(shown) { station in
                    StationRow(station: station) { use(station) }
                }
            }
        }
    }

    private var ownConsumption: Double? { FuelLog.average(FuelLog.consumption(controller.refuels)) }

    private func use(_ station: FuelStation) {
        if let price = station.price { calculator.detour = Dutch.number(price, decimals: 3) }
    }
}

private struct PriceFooter: View {
    let fetchedAt: Date?
    let sources: [FuelSource]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let fetchedAt {
                Text("Opgehaald om \(Dutch.clock(fetchedAt)). Afstand is hemelsbreed; controleer de rijrichting en de afrit.")
                if sources.contains(.france) || sources.contains(.italy) {
                    Text("In Frankrijk en Italië is niet bekend of een station open is. Prijzen ouder dan twee weken tonen we niet.")
                }
                if sources.contains(.italy) { Text("De Italiaanse lijst loopt minstens een dag achter.") }
                ForEach(sources, id: \.self) { Text($0.credit) }
            } else {
                Text("Je plek gaat afgerond op ongeveer een kilometer naar de prijsdienst.")
            }
        }
    }
}

private struct StationRow: View {
    let station: FuelStation
    let use: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        Menu {
            station.actions(openURL: openURL, use: use)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(station.name).font(.headline).foregroundStyle(Color.primary)
                    Text(station.address).font(.subheadline).foregroundStyle(Color.muted)
                    Text(station.detail).font(.caption).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer()
                if let price = station.price {
                    Text(Dutch.euro(price, decimals: 3)).font(.title3.bold()).monospacedDigit().foregroundStyle(Color.primary)
                }
            }
        }
    }
}

struct DetourInput {
    var route = "", detour = "", liters = "30", km = "", minutes = "", consumption = "6,0"
    /// Zodra de gebruiker zelf typt, blijft de app van dat veld af.
    var typedLiters = false, typedConsumption = false

    mutating func prefill(consumption average: Double?, liters room: Double) {
        if !typedConsumption { consumption = Dutch.number(average ?? 6, decimals: 1) }
        if !typedLiters { liters = Dutch.number(room) }
    }

    /// Voor de invoervelden: onthoudt dat de gebruiker er zelf iets in heeft gezet.
    var enteredLiters: String {
        get { liters }
        set { if newValue != liters { (liters, typedLiters) = (newValue, true) } }
    }

    var enteredConsumption: String {
        get { consumption }
        set { if newValue != consumption { (consumption, typedConsumption) = (newValue, true) } }
    }

    var result: Detour? {
        guard let route = Dutch.decimal(route), let detour = Dutch.decimal(detour), let liters = Dutch.decimal(liters),
              km.isEmpty || Dutch.decimal(km) != nil else { return nil }
        return Detour(routePrice: route, detourPrice: detour, liters: liters, extraKm: Dutch.decimal(km), consumption: Dutch.decimal(consumption))
    }
}

private struct DetourSection: View {
    @Binding var input: DetourInput
    /// Het vooraf ingevulde verbruik komt van de RDW en niet van je eigen tankbeurten.
    let usesFactory: Bool

    var body: some View {
        Section {
            NumberField(title: "Prijs op de route", text: $input.route, unit: "€/l")
            NumberField(title: "Prijs bij omrijden", text: $input.detour, unit: "€/l")
            NumberField(title: "Te tanken", text: $input.enteredLiters, unit: "l")
            NumberField(title: "Extra kilometers", text: $input.km, unit: "km")
            NumberField(title: "Extra tijd", text: $input.minutes, unit: "min", whole: true)
            NumberField(title: "Verbruik", text: $input.enteredConsumption, unit: "l/100 km")
            if let result = input.result { DetourResult(result: result, minutes: Dutch.whole(input.minutes)) }
        } header: {
            Text("Loont omrijden?")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Vergelijk dezelfde benzinesoort. Tel de kilometers heen en terug naar je route.")
                if usesFactory, !input.typedConsumption { Text("Het verbruik is een schatting volgens fabrieksopgave.") }
            }
        }
    }
}

private struct DetourResult: View {
    let result: Detour
    let minutes: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let net = result.net {
                Text(net >= 0 ? "Je bespaart ongeveer \(Dutch.euro(net))" : "Omrijden kost \(Dutch.euro(-net)) extra").font(.headline)
                Text(minutes.map { "Voor \($0) minuten extra rijden." } ?? "Vul de extra tijd in om die af te wegen.").font(.subheadline)
            } else {
                Text("Prijsverschil \(Dutch.euro(result.gross))").font(.headline)
                Text("Zonder extra kilometers is het echte voordeel nog onbekend.").font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
