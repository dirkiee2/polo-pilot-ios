import PoloCore
import SwiftUI

/// Eén rit: kaart, cijfers en alles wat je kunt verbeteren.
struct TripDetail: View {
    /// De velden met een getal. Die worden pas bewaard als je klaar bent met typen.
    private enum Field: Hashable { case startOdometer, endOdometer, consumption, price, detour }

    @Environment(TripController.self) private var controller
    @Environment(\.scenePhase) private var scenePhase
    let trip: Trip
    @State private var route: Route?
    @State private var showsMap = false
    @State private var newPlace: KnownPlace?
    @State private var startOdometer: String
    @State private var endOdometer: String
    @State private var consumption: String
    @State private var price: String
    @State private var detour: String
    @State private var showsTimes = false
    /// Aangepast maar nog niet bewaard. Alleen die velden worden weggeschreven.
    @State private var unsaved: Set<Field> = []
    @FocusState private var focus: Field?

    init(trip: Trip) {
        self.trip = trip
        _startOdometer = State(initialValue: trip.startOdometer.map(String.init) ?? "")
        _endOdometer = State(initialValue: trip.endOdometer.map(String.init) ?? "")
        _consumption = State(initialValue: trip.consumption.map { Dutch.number($0, decimals: 1) } ?? "")
        _price = State(initialValue: trip.pricePerLiter.map { Dutch.number($0, decimals: 3) } ?? "")
        _detour = State(initialValue: trip.privateDetourKm.map { Dutch.number($0, decimals: 1) } ?? "")
    }

    var body: some View {
        let refuels = controller.refuels(during: trip)
        Form {
            if trip.endMissing == true { endMissingSection }
            if let route, RouteMap.start(of: trip, route) != nil || RouteMap.end(of: trip, route) != nil {
                Section {
                    Button { showsMap = true } label: {
                        RouteMap(trip: trip, route: route, refuels: refuels, isInteractive: false)
                            .allowsHitTesting(false)
                            .frame(height: 240)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .accessibilityElement()
                    .accessibilityLabel("Kaart van de rit")
                    .accessibilityHint("Opent de kaart op het hele scherm")
                    .accessibilityAddTraits(.isButton)
                } footer: {
                    if route.isEmpty { Text("Van deze rit is geen route bewaard. Je ziet alleen vertrek en aankomst.") }
                }
            }
            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    Tile(title: "Afstand", value: "\(Dutch.number(trip.distanceKm, decimals: 1)) km", caption: trip.purpose.label)
                    Tile(title: "Rijtijd", value: Dutch.duration(trip.drivingSeconds(at: trip.endedAt ?? trip.startedAt)),
                         caption: "Pauze \(Dutch.duration(trip.breakSeconds))")
                    Tile(title: "Gemiddeld", value: averageSpeed.map { "\(Dutch.number($0)) km/u" } ?? "–", caption: "Tijdens het rijden")
                    Tile(title: "Hoogste", value: route?.topSpeed.map { "\(Dutch.number($0)) km/u" } ?? "–", caption: "Volgens GPS")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section {
                Picker("Soort rit", selection: purpose) {
                    ForEach(TripPurpose.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Kilometers volgens", value: trip.odometerKm != nil ? "Kilometerteller" : trip.isManual ? "Zelf ingevuld" : trip.hasGap ? "GPS, deels geschat" : "GPS")
                LabeledContent("Vertrek", value: Dutch.clock(trip.startedAt))
                if let end = trip.endedAt {
                    LabeledContent("Aankomst", value: Dutch.clock(end))
                    Button("Tijden aanpassen", systemImage: "clock") {
                        finishTyping()
                        showsTimes = true
                    }
                }
            }
            if !refuels.isEmpty {
                Section("Getankt tijdens deze rit") { ForEach(refuels) { RefuelRow(refuel: $0) } }
            }
            Section("Adressen") {
                TextField("Vertrekadres", text: address(\.start), axis: .vertical)
                placeRow(trip.start, "vertrek")
                TextField("Aankomstadres", text: address(\.end), axis: .vertical)
                placeRow(trip.end, "aankomst")
            }
            odometerSection
            fuelSection
            Section {
                TextField("Bijvoorbeeld het doel van de rit", text: bind(\.note), axis: .vertical)
            } header: {
                Text("Notitie")
            } footer: {
                if trip.purpose == .business { Text("Noteer hier het doel van de rit, bijvoorbeeld de klant die je bezocht.") }
            }
            if trip.purpose == .business || trip.deviatingRoute != nil || trip.privateDetourKm != nil { registrationSection }
        }
        .nightBackground()
        .task(id: trip.id) { route = await controller.route(of: trip.id) }
        .sheet(item: $newPlace) { PlaceEditor(place: $0) }
        .fullScreenCover(isPresented: $showsMap) {
            if let route { RouteMapScreen(trip: trip, route: route, refuels: refuels) }
        }
        .sheet(isPresented: $showsTimes) { TripTimesSheet(trip: trip) }
        .modifier(TripEditMenu(trip: trip, prepare: finishTyping))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Dutch.day(trip.startedAt))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: startOdometer) { unsaved.insert(.startOdometer) }
        .onChange(of: endOdometer) { unsaved.insert(.endOdometer) }
        .onChange(of: consumption) { unsaved.insert(.consumption) }
        .onChange(of: price) { unsaved.insert(.price) }
        .onChange(of: detour) { unsaved.insert(.detour) }
        .onChange(of: focus) { commit(except: focus) }
        .onChange(of: scenePhase) { _, phase in if phase != .active { commit() } }
        .onDisappear { commit() }
        .toolbar {
            // Het cijfertoetsenbord heeft zelf geen knop om te sluiten.
            ToolbarItemGroup(placement: .keyboard) {
                if focus != nil {
                    Spacer()
                    Button("Gereed", action: finishTyping)
                }
            }
        }
    }

    private func finishTyping() {
        focus = nil
        commit()
    }

    /// Bewaart alles wat je hebt aangepast, behalve het veld waarin je nog typt.
    /// Een ongeldig getal blijft staan, met de melding eronder.
    private func commit(except typing: Field? = nil) {
        for field in unsaved where field != typing {
            switch field {
            case .startOdometer: save(field, startOdometer, Dutch.whole) { $0.startOdometer = $1 }
            case .endOdometer:
                save(field, endOdometer, Dutch.whole) {
                    $0.endOdometer = $1
                    // Met de stand bij aankomst kloppen de kilometers weer.
                    if $0.odometerKm != nil { $0.endMissing = nil }
                }
            case .consumption: save(field, consumption, Dutch.decimal) { $0.consumption = $1 }
            case .price: save(field, price, Dutch.decimal) { $0.pricePerLiter = $1 }
            case .detour: save(field, detour, Dutch.decimal) { $0.privateDetourKm = $1 }
            }
        }
    }

    private func save<Value>(_ field: Field, _ text: String, _ parse: (String) -> Value?, _ set: (inout Trip, Value?) -> Void) {
        let value = parse(text)
        guard text.isEmpty || value != nil else { return }
        unsaved.remove(field)
        edit { set(&$0, value) }
    }

    private var endMissingSection: some View {
        Section {
            Label("De opname stopte onderweg. Vul de kilometerstand bij aankomst in of pas de tijd aan.",
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.warning)
        }
    }

    private var odometerSection: some View {
        Section {
            NumberField(title: "Beginstand", text: $startOdometer, unit: "km", whole: true)
                .focused($focus, equals: .startOdometer)
            NumberField(title: "Eindstand", text: $endOdometer, unit: "km", whole: true)
                .focused($focus, equals: .endOdometer)
        } header: {
            Text("Kilometerteller")
        } footer: {
            if let start = trip.startOdometer, let end = trip.endOdometer, end < start {
                Text("De eindstand is lager dan de beginstand. De afstand komt nu uit GPS.")
            }
        }
    }

    private var fuelSection: some View {
        Section {
            NumberField(title: "Gemiddeld verbruik", text: $consumption, unit: "l/100 km")
                .focused($focus, equals: .consumption)
            NumberField(title: "Literprijs", text: $price, unit: "€")
                .focused($focus, equals: .price)
            if let liters = trip.liters { LabeledContent("Verbruikt, schatting", value: "\(Dutch.number(liters, decimals: 1)) l") }
            if let cost = trip.fuelCost { LabeledContent("Kosten, schatting", value: Dutch.euro(cost)) }
        } header: {
            Text("Brandstof")
        } footer: {
            Text("Dit zijn de kosten van verbruikte brandstof, niet wat je aan de pomp betaalde.")
        }
    }

    private var registrationSection: some View {
        Section {
            TextField("Afwijkende route", text: Binding(get: { trip.deviatingRoute ?? "" },
                                                        set: { new in edit { $0.deviatingRoute = new.isEmpty ? nil : new } }), axis: .vertical)
            NumberField(title: "Privé omgereden", text: $detour, unit: "km")
                .focused($focus, equals: .detour)
        } header: {
            Text("Rittenregistratie")
        } footer: {
            if (trip.privateDetourKm ?? 0) > trip.distanceKm {
                Text("Je hebt meer omgereden kilometers ingevuld dan de rit lang is.").foregroundStyle(Color.warning)
            } else {
                Text("Alleen invullen als je anders reed dan normaal, of privé bent omgereden. Die kilometers tellen als privé.")
            }
        }
    }

    private var averageSpeed: Double? {
        let hours = trip.drivingSeconds(at: trip.endedAt ?? trip.startedAt) / 3600
        return hours > 1 / 60 ? trip.distanceKm / hours : nil
    }

    private func edit(_ change: (inout Trip) -> Void) { controller.edit(trip.id, change) }

    /// Zelf de soort kiezen telt als nakijken.
    private var purpose: Binding<TripPurpose> {
        Binding(get: { trip.purpose }, set: { new in
            edit {
                $0.purpose = new
                $0.needsReview = false
            }
        })
    }

    @ViewBuilder private func placeRow(_ place: Place?, _ end: String) -> some View {
        if let known = PlaceRules.match(place, in: controller.places) {
            Label(known.name, systemImage: known.kind.symbol).foregroundStyle(Color.muted)
                .accessibilityLabel("Vaste plek bij \(end): \(known.name)")
        } else if let place, place.hasLocation {
            Button("Bewaar als vaste plek", systemImage: "mappin.and.ellipse") { newPlace = .new(at: place) }
                .accessibilityLabel("Bewaar \(end) als vaste plek")
        }
    }

    private func bind<Value: Sendable>(_ path: WritableKeyPath<Trip, Value> & Sendable) -> Binding<Value> {
        Binding(get: { trip[keyPath: path] }, set: { new in edit { $0[keyPath: path] = new } })
    }

    private func address(_ path: WritableKeyPath<Trip, Place?> & Sendable) -> Binding<String> {
        Binding(get: { trip[keyPath: path]?.address ?? "" }, set: { new in
            edit {
                var place = $0[keyPath: path] ?? Place(latitude: 0, longitude: 0)
                place.address = new
                // Zonder plek en zonder adres blijft er niets over om te bewaren.
                $0[keyPath: path] = new.isEmpty && !place.hasLocation ? nil : place
            }
        })
    }
}
