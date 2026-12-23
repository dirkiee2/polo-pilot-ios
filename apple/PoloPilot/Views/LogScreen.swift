import PoloCore
import SwiftUI

/// Waar je in het tabblad Ritten heen kunt.
enum LogRoute: Hashable {
    case trip(UUID), check, review, journeys, journey(UUID), report
}

enum LogSection: Hashable { case trips, stats }

struct LogScreen: View {
    @Environment(TripController.self) private var controller
    @Binding var section: LogSection
    @State private var tripToDelete: Trip?
    @State private var path: [LogRoute] = []
    @State private var showsAdd = false
    @State private var filter = TripFilter()
    @State private var showsFilter = false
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
                case .journeys: JourneyListScreen()
                case .journey(let id): JourneyDetail(id: id)
                case .report: TaxReportScreen()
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
        // Een verwijderde reis mag niet als filter blijven hangen, dan lijkt de lijst leeg.
        .onChange(of: controller.journeys) {
            if let id = filter.journeyID, !controller.journeys.contains(where: { $0.id == id }) { filter.journeyID = nil }
        }
        #if DEBUG
        .onAppear {
            switch Demo.screen {
            case "kaart", "splitsen": if let id = controller.trips.first?.id { path = [.trip(id)] }
            case "toevoegen": showsAdd = true
            case "sluitcontrole": path = [.check]
            case "nakijken": path = [.review]
            case "zoeken":
                filter.query = "utrecht"
                filter.purpose = .business
            case "reizen": path = [.journeys]
            case "reis": if let id = controller.journeys.first?.id { path = [.journeys, .journey(id)] }
            case "rapport", "rapport-lease": path = [.report]
            default: break
            }
        }
        #endif
    }

    private var tripList: some View {
        let shown = filter.isActive
            ? filter.apply(to: controller.trips, places: controller.places, journeys: controller.journeys, now: Date(), calendar: .current)
            : controller.trips
        return List {
            reviewRow
            if issueCount > 0 {
                NavigationLink(value: LogRoute.check) {
                    Label(issueCount == 1 ? "1 kilometerstand sluit niet aan" : "\(issueCount) kilometerstanden sluiten niet aan",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(Color.warning)
                }
            }
            if !filter.isActive, !controller.trips.isEmpty || !controller.journeys.isEmpty {
                Section {
                    NavigationLink(value: LogRoute.journeys) { Label("Reizen", systemImage: "suitcase") }
                    NavigationLink(value: LogRoute.report) { Label("Belastingrapport", systemImage: "doc.text") }
                }
            }
            if !controller.trips.isEmpty { totals(shown) }
            if filter.isActive, shown.isEmpty { noMatches }
            ForEach(months(shown), id: \.start) { month in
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
        .nightBackground()
        .searchable(text: $filter.query, prompt: "Adres, plaats of notitie")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Filter", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                    showsFilter = true
                }
                .accessibilityValue(filter.isActive ? "Aan" : "Uit")
            }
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
        .sheet(isPresented: $showsFilter) { TripFilterSheet(filter: $filter) }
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

    /// Zonder filter de totalen van dit jaar, met filter van precies wat in de lijst staat.
    private func totals(_ shown: [Trip]) -> some View {
        let calendar = Calendar.current, year = calendar.component(.year, from: Date())
        let counted = filter.isActive ? shown : shown.filter { calendar.component(.year, from: $0.startedAt) == year }
        return Section {
            LabeledContent("Zakelijk", value: "\(Dutch.number(counted.reduce(0) { $0 + $1.businessKm })) km")
            if !filter.isActive, let use = controller.personalUse {
                PersonalLimitRow(use: use)
            } else {
                LabeledContent("Privé", value: "\(Dutch.number(counted.reduce(0) { $0 + $1.personalKm })) km")
            }
            if filter.isActive {
                Button("Wis filter") { filter = TripFilter() }
            }
        } header: {
            Text(filter.isActive ? "Volgens je filter: \(shown.count) van \(controller.trips.count) ritten" : "Dit jaar")
        }
    }

    private var noMatches: some View {
        Section {
            ContentUnavailableView {
                Label("Geen ritten gevonden", systemImage: "magnifyingglass")
            } description: {
                Text("Geen rit past bij je zoekwoord en filter.")
            } actions: {
                Button("Wis filter") { filter = TripFilter() }
            }
        }
    }

    private func months(_ trips: [Trip]) -> [(start: Date, trips: [Trip])] {
        let calendar = Calendar.current
        return Dictionary(grouping: trips) { calendar.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt }
            .map { (start: $0.key, trips: $0.value.sorted { $0.startedAt > $1.startedAt }) }
            .sorted { $0.start > $1.start }
    }
}

/// Privé met een auto van de zaak: hoeveel van de grens, in cijfers, een balkje en woorden.
private struct PersonalLimitRow: View {
    let use: PersonalUse

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Privé", value: use.text)
            ProgressView(value: min(max(use.wholeKm, 0), use.limitKm), total: max(1, use.limitKm))
                .tint(use.status == .good ? Color.good : use.status == .soon ? Color.warning : Color.late)
                .accessibilityHidden(true)
            StatusLabel(status: use.status, text: use.statusText)
            if use.needsReview > 0 {
                Text(use.needsReview == 1 ? "1 rit is nog niet nagekeken en telt mee zoals hij nu staat."
                     : "\(use.needsReview) ritten zijn nog niet nagekeken en tellen mee zoals ze nu staan.")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        }
        .accessibilityElement(children: .combine)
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

struct TripRow: View {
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
                .font(.subheadline).foregroundStyle(Color.muted).lineLimit(2)
            HStack {
                Text(trip.purpose.label).font(.caption.weight(.semibold)).foregroundStyle(trip.purpose == .business ? Color.pilot : .muted)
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
    @State private var detour: String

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
        .modifier(TripEditMenu(trip: trip))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Dutch.day(trip.startedAt))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: startOdometer) { _, new in if new.isEmpty || Dutch.whole(new) != nil { edit { $0.startOdometer = Dutch.whole(new) } } }
        .onChange(of: endOdometer) { _, new in if new.isEmpty || Dutch.whole(new) != nil { edit { $0.endOdometer = Dutch.whole(new) } } }
        .onChange(of: consumption) { _, new in if new.isEmpty || Dutch.decimal(new) != nil { edit { $0.consumption = Dutch.decimal(new) } } }
        .onChange(of: price) { _, new in if new.isEmpty || Dutch.decimal(new) != nil { edit { $0.pricePerLiter = Dutch.decimal(new) } } }
        .onChange(of: detour) { _, new in if new.isEmpty || Dutch.decimal(new) != nil { edit { $0.privateDetourKm = Dutch.decimal(new) } } }
    }

    private var registrationSection: some View {
        Section {
            TextField("Afwijkende route", text: Binding(get: { trip.deviatingRoute ?? "" },
                                                        set: { new in edit { $0.deviatingRoute = new.isEmpty ? nil : new } }), axis: .vertical)
            NumberField(title: "Privé omgereden", text: $detour, unit: "km")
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
