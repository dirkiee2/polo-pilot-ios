import PoloCore
import SwiftUI

struct FuelScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(FuelService.self) private var fuel
    @Environment(Settings.self) private var settings
    @State private var calculator = DetourInput()
    @State private var addsRefuel = false
    @State private var showsMap = false
    @State private var comparison = RouteComparison()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { addsRefuel = true } label: {
                        Label("Ik heb getankt", systemImage: "fuelpump.fill").font(.headline).frame(maxWidth: .infinity)
                    }
                    .foregroundStyle(Color.night)
                    .listRowBackground(Color.pilot)
                }
                if let last = controller.refuels.first {
                    let periods = FuelLog.consumption(controller.refuels)
                    Section("Tankbeurten") {
                        if let average = FuelLog.average(periods) {
                            LabeledContent("Gemiddeld verbruik", value: "\(Dutch.number(average, decimals: 1)) l/100 km")
                        }
                        RefuelRow(refuel: last, consumption: periods.first { $0.id == last.id }?.per100)
                        NavigationLink("Alle tankbeurten") { RefuelLog() }
                    }
                }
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
                } footer: {
                    PriceFooter(fetchedAt: fuel.fetchedAt, sources: fuel.sources)
                }
                RouteComparisonSection(model: comparison, liters: Dutch.decimal(calculator.liters),
                                       consumption: Dutch.decimal(calculator.consumption), use: { use($0) })
                DetourSection(input: $calculator, usesFactory: ownConsumption == nil && controller.car.factory != nil)
            }
            .nightBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Tanken")
            .sheet(isPresented: $addsRefuel) { RefuelSheet() }
        }
        .onAppear {
            calculator.prefill(consumption: ownConsumption ?? controller.car.factory,
                               liters: CarEstimate.litersToFill(fuel: controller.fuelEstimate, tankLiters: controller.car.tankLiters))
        }
        #if DEBUG
        .onAppear {
            if Demo.screen == "getankt" { addsRefuel = true }
            switch Demo.screen {
            case "omrijden": comparison.loadDemo(Demo.detourOptions)
            case "tanken": fuel.loadDemo(Demo.stations)
            case "tanken-kaart":
                fuel.loadDemo(Demo.borderStations, sources: [.austria, .italy])
                showsMap = true
            case "tanken-grens":
                fuel.loadDemo(Demo.borderStations, sources: [.austria, .italy], message: "Duitse prijzen ophalen lukt nu niet.")
            default: return
            }
            if Demo.screen == "omrijden" { return }
            calculator = DetourInput(route: "1,899", detour: "1,749", liters: "30", km: "6", minutes: "9", consumption: "6,0",
                                     typedLiters: true, typedConsumption: true)
        }
        #endif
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
