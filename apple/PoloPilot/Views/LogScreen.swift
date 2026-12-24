import PoloCore
import SwiftUI

/// Waar je in het tabblad Ritten heen kunt.
enum LogRoute: Hashable {
    case trip(UUID), check, review, report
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
                VStack(spacing: 8) {
                    ActiveTripCard()
                    Picker("Onderdeel", selection: $section) {
                        Text("Ritten").tag(LogSection.trips)
                        Text("Statistiek").tag(LogSection.stats)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .navigationTitle("Ritten")
            .navigationDestination(for: LogRoute.self) { route in
                switch route {
                case .check: OdometerCheckScreen()
                case .review: ReviewScreen()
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
            case "rapport", "rapport-lease": path = [.report]
            default: break
            }
        }
        #endif
    }

    private var tripList: some View {
        let shown = filter.isActive
            ? filter.apply(to: controller.trips, places: controller.places, now: Date(), calendar: .current)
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
            if !filter.isActive, !controller.trips.isEmpty {
                Section {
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
