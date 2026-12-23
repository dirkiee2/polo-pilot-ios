import PoloCore
import SwiftUI

/// Waar je in het tabblad Ritten heen kunt.
enum LogRoute: Hashable {
    case trip(UUID), check, review
}

enum LogSection: Hashable { case trips, stats }

struct LogScreen: View {
    @Environment(TripController.self) private var controller
    @Binding var section: LogSection
    @State private var tripToDelete: Trip?
    @State private var path: [LogRoute] = []
    @State private var showsAdd = false
    /// Alleen opnieuw berekend als de ritten veranderen.
    @State private var issueCount = 0

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch section {
                case .trips: tripList
                case .stats: StatsScreen()
                }
            }
            .safeAreaBar(edge: .top) {
                Picker("Onderdeel", selection: $section) {
                    Text("Ritten").tag(LogSection.trips)
                    Text("Statistiek").tag(LogSection.stats)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .navigationTitle("Ritten")
            .navigationDestination(for: LogRoute.self) { route in
                switch route {
                case .check: OdometerCheckScreen()
                case .review: ReviewScreen()
                case .trip(let id):
                    // Na splitsen verandert de eindtijd. Dan beginnen de invoervelden en de kaart opnieuw.
                    if let trip = controller.trips.first(where: { $0.id == id }) { TripDetail(trip: trip).id(trip.endedAt) }
                }
            }
        }
        .onChange(of: controller.trips, initial: true) {
            issueCount = OdometerCheck.issues(trips: controller.trips).count
            // Een rit die is samengevoegd of verwijderd, gaat uit beeld.
            path.removeAll { route in
                guard case .trip(let id) = route else { return false }
                return !controller.trips.contains { $0.id == id }
            }
        }
        #if DEBUG
        .onAppear {
            switch Demo.screen {
            case "kaart", "splitsen": if let id = controller.trips.first?.id { path = [.trip(id)] }
            case "toevoegen": showsAdd = true
            case "sluitcontrole": path = [.check]
            case "nakijken": path = [.review]
            default: break
            }
        }
        #endif
    }

    private var tripList: some View {
        List {
            reviewRow
            if issueCount > 0 {
                NavigationLink(value: LogRoute.check) {
                    Label(issueCount == 1 ? "1 kilometerstand sluit niet aan" : "\(issueCount) kilometerstanden sluiten niet aan",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(Color.warning)
                }
            }
            if !controller.trips.isEmpty {
                Section {
                    LabeledContent("Zakelijk", value: total(.business))
                    LabeledContent("Privé", value: total(.personal))
                } header: {
                    Text("Dit jaar")
                }
            }
            ForEach(months, id: \.start) { month in
                Section {
                    ForEach(month.trips) { trip in
                        NavigationLink(value: LogRoute.trip(trip.id)) { TripRow(trip: trip) }
                            .swipeActions {
                                Button("Verwijder", systemImage: "trash") { tripToDelete = trip }.tint(.red)
                            }
                    }
                } header: {
                    HStack {
                        Text(month.start.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).month(.wide).year()))
                        Spacer()
                        Text("\(Dutch.number(month.trips.reduce(0) { $0 + $1.distanceKm })) km").monospacedDigit()
                    }
                }
            }
        }
        .overlay {
            if controller.trips.isEmpty {
                ContentUnavailableView("Nog geen ritten", systemImage: "road.lanes", description: Text("Een afgeronde rit staat hier vanzelf."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Voeg een rit toe", systemImage: "plus") { showsAdd = true }
            }
            if !controller.trips.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: CSVFile(name: "Ritten Polo Pilot", text: TripExport.csv(controller.trips)), preview: SharePreview("Ritten Polo Pilot")) {
                        Label("Exporteer als CSV", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .sheet(isPresented: $showsAdd) { AddTripSheet() }
        .alert("Rit verwijderen?", isPresented: Binding(get: { tripToDelete != nil }, set: { if !$0 { tripToDelete = nil } }), presenting: tripToDelete) { trip in
            Button("Verwijder", role: .destructive) { controller.delete(trip) }
            Button("Annuleer", role: .cancel) {}
        } message: { trip in
            Text("De rit van \(Dutch.day(trip.startedAt)) verdwijnt uit je registratie.")
        }
    }

    @ViewBuilder private var reviewRow: some View {
        let count = controller.trips.filter(\.needsReview).count
        if count > 0 {
            NavigationLink(value: LogRoute.review) {
                Label(count == 1 ? "1 rit nakijken" : "\(count) ritten nakijken", systemImage: "checklist")
                    .font(.headline).foregroundStyle(Color.pilot)
            }
        }
    }

    private var months: [(start: Date, trips: [Trip])] {
        let calendar = Calendar.current
        return Dictionary(grouping: controller.trips) { calendar.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt }
            .map { (start: $0.key, trips: $0.value.sorted { $0.startedAt > $1.startedAt }) }
            .sorted { $0.start > $1.start }
    }

    private func total(_ purpose: TripPurpose) -> String {
        let calendar = Calendar.current, year = calendar.component(.year, from: Date())
        let km = controller.trips.filter { $0.purpose == purpose && calendar.component(.year, from: $0.startedAt) == year }
            .reduce(0) { $0 + $1.distanceKm }
        return "\(Dutch.number(km)) km"
    }
}

struct CSVFile: Transferable {
    let name: String
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName { $0.name + ".csv" }
    }
}

private struct TripRow: View {
    @Environment(TripController.self) private var controller
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Dutch.day(trip.startedAt)).font(.headline)
                Spacer()
                Text("\(Dutch.number(trip.distanceKm)) km").font(.headline).monospacedDigit()
            }
            Text("\(name(trip.start) ?? "Onbekend vertrek") → \(name(trip.end) ?? "onbekende aankomst")")
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            HStack {
                Text(trip.purpose.label).font(.caption.weight(.semibold)).foregroundStyle(trip.purpose == .business ? Color.pilot : .secondary)
                if trip.needsReview {
                    Label("Nakijken", systemImage: "questionmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(Color.warning)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func name(_ place: Place?) -> String? { PlaceRules.label(place, in: controller.places) }
}

private struct TripDetail: View {
    @Environment(TripController.self) private var controller
    let trip: Trip
    @State private var route: Route?
    @State private var showsMap = false
    @State private var newPlace: KnownPlace?
    @State private var startOdometer: String
    @State private var endOdometer: String
    @State private var consumption: String
    @State private var price: String

    init(trip: Trip) {
        self.trip = trip
        _startOdometer = State(initialValue: trip.startOdometer.map(String.init) ?? "")
        _endOdometer = State(initialValue: trip.endOdometer.map(String.init) ?? "")
        _consumption = State(initialValue: trip.consumption.map { Dutch.number($0, decimals: 1) } ?? "")
        _price = State(initialValue: trip.pricePerLiter.map { Dutch.number($0, decimals: 3) } ?? "")
    }

    var body: some View {
        let refuels = controller.refuels(during: trip)
        Form {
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
            Section {
                NumberField(title: "Beginstand", text: $startOdometer, unit: "km", whole: true)
                NumberField(title: "Eindstand", text: $endOdometer, unit: "km", whole: true)
            } header: {
                Text("Kilometerteller")
            } footer: {
                if let start = trip.startOdometer, let end = trip.endOdometer, end < start {
                    Text("De eindstand is lager dan de beginstand. De afstand komt nu uit GPS.")
                }
            }
            Section {
                NumberField(title: "Gemiddeld verbruik", text: $consumption, unit: "l/100 km")
                NumberField(title: "Literprijs", text: $price, unit: "€")
                if let liters = trip.liters { LabeledContent("Verbruikt, schatting", value: "\(Dutch.number(liters, decimals: 1)) l") }
                if let cost = trip.fuelCost { LabeledContent("Kosten, schatting", value: Dutch.euro(cost)) }
            } header: {
                Text("Brandstof")
            } footer: {
                Text("Dit zijn de kosten van verbruikte brandstof, niet wat je aan de pomp betaalde.")
            }
            Section {
                TextField("Bijvoorbeeld het doel van de rit", text: bind(\.note), axis: .vertical)
            } header: {
                Text("Notitie")
            } footer: {
                if trip.purpose == .business { Text("Noteer hier ook een afwijkende route en de kilometers van een privé-omweg.") }
            }
        }
        .task(id: trip.id) { route = await controller.route(of: trip.id) }
        .sheet(item: $newPlace) { PlaceEditor(place: $0) }
        .fullScreenCover(isPresented: $showsMap) {
            if let route { RouteMapScreen(trip: trip, route: route, refuels: refuels) }
        }
        .modifier(TripEditMenu(trip: trip))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Dutch.day(trip.startedAt))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: startOdometer) { _, new in if new.isEmpty || Dutch.whole(new) != nil { edit { $0.startOdometer = Dutch.whole(new) } } }
        .onChange(of: endOdometer) { _, new in if new.isEmpty || Dutch.whole(new) != nil { edit { $0.endOdometer = Dutch.whole(new) } } }
        .onChange(of: consumption) { _, new in if new.isEmpty || Dutch.decimal(new) != nil { edit { $0.consumption = Dutch.decimal(new) } } }
        .onChange(of: price) { _, new in if new.isEmpty || Dutch.decimal(new) != nil { edit { $0.pricePerLiter = Dutch.decimal(new) } } }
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
            Label(known.name, systemImage: known.kind.symbol).foregroundStyle(.secondary)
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
