import PoloCore
import SwiftUI

/// Waar je in het tabblad Ritten heen kunt.
enum LogRoute: Hashable {
    case trip(UUID), check, review, report, deleted, automation
}

enum LogSection: Hashable { case trips, stats }

struct LogScreen: View {
    @Environment(TripController.self) private var controller
    @Binding var section: LogSection
    /// Vanaf het tabblad Auto gevraagd om deze rit te openen.
    @Binding var requestedTrip: UUID?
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
                case .stats: StatsScreen(section: $section)
                }
            }
            .navigationTitle("Ritten")
            .navigationDestination(for: LogRoute.self) { route in
                switch route {
                case .check: OdometerCheckScreen()
                case .review: ReviewScreen()
                case .report: TaxReportScreen()
                case .deleted: DeletedTripsScreen()
                case .automation: AutomationGuide()
                case .trip(let id):
                    // Na splitsen verandert de eindtijd. Dan beginnen de invoervelden en de kaart opnieuw.
                    if let trip = controller.trips.first(where: { $0.id == id }) { TripDetail(trip: trip).id(trip.endedAt) }
                }
            }
        }
        .onChange(of: controller.refuels) { countIssues() }
        .onChange(of: controller.car) { countIssues() }
        .onChange(of: controller.trips, initial: true) {
            countIssues()
            // Een rit die is samengevoegd of verwijderd, gaat uit beeld.
            path.removeAll { route in
                guard case .trip(let id) = route else { return false }
                return !controller.trips.contains { $0.id == id }
            }
        }
        .onChange(of: requestedTrip, initial: true) {
            guard let id = requestedTrip else { return }
            requestedTrip = nil
            section = .trips
            path = [.trip(id)]
        }
        #if DEBUG
        .onAppear {
            switch Demo.screen {
            case "kaart", "splitsen": if let id = controller.trips.first?.id { path = [.trip(id)] }
            case "toevoegen": showsAdd = true
            case "sluitcontrole": path = [.check]
            case "nakijken": path = [.review]
            case "verwijderd": path = [.deleted]
            case "zoeken":
                filter.query = "utrecht"
                filter.purpose = .business
            case "rapport", "rapport-lease": path = [.report]
            default: break
            }
        }
        #endif
    }

    private func countIssues() {
        issueCount = OdometerCheck.issues(trips: controller.trips, refuels: controller.refuels, car: controller.car,
                                          activeSince: controller.active?.trip.startedAt).count
    }

    private var tripList: some View {
        let shown = filter.isActive
            ? filter.apply(to: controller.trips, places: controller.places, now: Date(), calendar: .current)
            : controller.trips
        return List {
            Section {
                LogHeader(section: $section)
                    .padding(.bottom, 8)
                    // Een rij is minstens zo hoog. Zonder dit staat de schakelaar in het midden en verspringt hij bij het wisselen.
                    .frame(minHeight: 54, alignment: .top)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .listSectionSpacing(0)
            reviewRow
            if issueCount > 0 {
                NavigationLink(value: LogRoute.check) {
                    Label(issueCount == 1 ? "1 kilometerstand sluit niet aan" : "\(issueCount) kilometerstanden sluiten niet aan",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(Color.warning)
                }
            }
            if filter.isActive {
                filterTotals(shown)
                if shown.isEmpty { noMatches }
            } else if !controller.trips.isEmpty {
                summary
            } else {
                empty
            }
            ForEach(TripSection.make(shown, now: Date(), calendar: .current)) { group in
                Section {
                    ForEach(group.trips) { trip in
                        NavigationLink(value: LogRoute.trip(trip.id)) {
                            TripRow(trip: trip, showsDay: group.kind != .today && group.kind != .yesterday)
                        }
                        .swipeActions {
                            Button("Verwijder", systemImage: "trash") { tripToDelete = trip }.tint(.red)
                        }
                    }
                    if group.trips.isEmpty {
                        Text("De ritten van deze maand staan hierboven.").font(.subheadline).foregroundStyle(Color.muted)
                    }
                } header: {
                    header(group)
                }
            }
            if !controller.deletedTrips.isEmpty {
                Section {
                    NavigationLink(value: LogRoute.deleted) { Label("Onlangs verwijderd", systemImage: "trash") }
                }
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
                    // Ook met een filter aan bereikbaar. De CSV geeft altijd alle ritten.
                    Menu("Delen", systemImage: "square.and.arrow.up") {
                        Button("Belastingrapport", systemImage: "doc.text") { path.append(.report) }
                        ShareLink(item: CSVFile(name: "Ritten Polo Pilot", text: TripExport.csv(controller.trips)), preview: SharePreview("Ritten Polo Pilot")) {
                            Label("Alle ritten als CSV", systemImage: "tablecells")
                        }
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
            Text("De rit van \(Dutch.day(trip.startedAt)) verdwijnt uit je registratie. Je kunt hem 30 dagen terughalen.")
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

    /// Deze week, en wat er privé over is of anders de stand van dit jaar.
    private var summary: some View {
        let calendar = Calendar.current, now = Date()
        let week = Statistics(trips: controller.trips, refuels: [], interval: StatsPeriod.week.interval(now: now, calendar: calendar),
                              step: .day, calendar: calendar)
        let year = Statistics(trips: controller.trips, refuels: [], interval: StatsPeriod.year.interval(now: now, calendar: calendar),
                              step: .month, calendar: calendar)
        return Section {
            LabeledContent("Deze week", value: "\(Dutch.number(week.km)) km")
            if let use = controller.personalUse {
                // Geen `Label` in een `LabeledContent`: die rij werd in de lijst vele malen te hoog.
                HStack(spacing: 6) {
                    Text("Privé")
                    Spacer(minLength: 8)
                    Group {
                        Image(systemName: use.status == .good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").accessibilityHidden(true)
                        Text(use.status == .late ? use.leftText : "\(use.leftText) van \(Dutch.number(use.limitKm)) km")
                    }
                    .foregroundStyle(use.status == .good ? Color.muted : use.status == .soon ? Color.warning : Color.late)
                }
                .accessibilityElement(children: .combine)
            } else {
                LabeledContent("Dit jaar", value: "Zakelijk \(Dutch.number(year.businessKm)) km · Privé \(Dutch.number(year.personalKm)) km")
            }
        }
    }

    /// Met een filter aan volgen de totalen precies wat in de lijst staat.
    private func filterTotals(_ shown: [Trip]) -> some View {
        Section {
            LabeledContent("Zakelijk", value: "\(Dutch.number(shown.reduce(0) { $0 + $1.businessKm })) km")
            LabeledContent("Privé", value: "\(Dutch.number(shown.reduce(0) { $0 + $1.personalKm })) km")
            Button("Wis filter") { filter = TripFilter() }
        } header: {
            Text("Volgens je filter: \(shown.count) van \(controller.trips.count) ritten")
        }
    }

    private func header(_ group: TripSection) -> some View {
        let title = switch group.kind {
        case .today: "Vandaag"
        case .yesterday: "Gisteren"
        case .month(let start): start.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).month(.wide).year())
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Dutch.number(group.km)) km").monospacedDigit()
            }
            if let note = group.note { Text(note).font(.caption) }
        }
        .accessibilityElement(children: .combine)
    }

    /// Belooft alleen dat het vanzelf gaat als de opdracht al eens heeft gedraaid.
    private var empty: some View {
        Section {
            ContentUnavailableView {
                Label("Nog geen ritten", systemImage: "road.lanes")
            } description: {
                Text(controller.settings.lastStartShortcut == nil
                     ? "Tik op Start rit bij Auto, of voeg een rit toe met het plusje. Wil je dat ritten vanzelf starten? Stel dat eerst in."
                     : "Een afgeronde rit staat hier. Met CarPlay start je rit vanzelf.")
            } actions: {
                Button("Ritten vanzelf") { path = [.automation] }
            }
        }
        .listRowBackground(Color.clear)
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
}

/// De lopende rit en de schakelaar. Scrolt mee met de pagina: vastgezet onder de grote titel schoof die eroverheen,
/// want bij het scrollen verandert de titelbalk van hoogte.
struct LogHeader: View {
    @Binding var section: LogSection

    var body: some View {
        VStack(spacing: 8) {
            ActiveTripCard()
            Picker("Onderdeel", selection: $section) {
                Text("Ritten").tag(LogSection.trips)
                Text("Statistiek").tag(LogSection.stats)
            }
            .pickerStyle(.segmented)
        }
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
    /// Onder Vandaag en Gisteren staat de dag al in het kopje.
    let showsDay: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(when).font(.headline).monospacedDigit()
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
            if trip.endMissing == true {
                Label("Einde niet opgenomen", systemImage: "exclamationmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(Color.warning)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var when: String {
        let times = Dutch.times(trip.startedAt, trip.endedAt)
        return showsDay ? "\(Dutch.shortDay(trip.startedAt, now: trip.startedAt, calendar: .current)) · \(times)" : times
    }

    private func name(_ place: Place?) -> String? { PlaceRules.label(place, in: controller.places) }
}
