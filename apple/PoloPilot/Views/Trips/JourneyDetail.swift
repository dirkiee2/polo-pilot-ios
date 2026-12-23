import Charts
import MapKit
import PoloCore
import SwiftUI

/// Een reis in het geheel: kaart, cijfers, kosten en hoogteprofiel.
struct JourneyDetail: View {
    /// Alles wat uit de routebestanden komt, in één keer buiten het hoofdscherm berekend.
    private struct Loaded: Sendable {
        var lines: [[RoutePoint]]
        var profile: ElevationProfile
    }

    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var loaded: Loaded?
    @State private var edited: Journey?
    @State private var showsDelete = false
    @State private var showsMap = false

    var body: some View {
        if let journey = controller.journeys.first(where: { $0.id == id }) {
            content(journey)
        }
    }

    private func content(_ journey: Journey) -> some View {
        let summary = JourneySummary(journey, trips: controller.trips, refuels: controller.refuels,
                                     expenses: controller.garage.data.expenses, calendar: .current,
                                     fuelByCard: controller.car.paysFuelByCard)
        return List {
            mapSection(summary)
            figures(summary)
            costs(summary)
            elevation
            Section("Ritten") {
                ForEach(summary.trips) { trip in
                    NavigationLink(value: LogRoute.trip(trip.id)) { TripRow(trip: trip) }
                }
            }
            Section {
                Button("Verwijder deze reis", role: .destructive) { showsDelete = true }
            }
        }
        .nightBackground()
        .navigationTitle(journey.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Wijzig") { edited = journey } }
        }
        .task(id: summary.trips) { await load(summary.trips) }
        .sheet(item: $edited) { JourneyEditor(journey: $0) }
        .fullScreenCover(isPresented: $showsMap) {
            NavigationStack {
                JourneyMap(lines: loaded?.lines ?? [], trips: summary.trips, isInteractive: true)
                    .navigationTitle(journey.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit", role: .close) { showsMap = false } } }
            }
        }
        .alert("Reis verwijderen?", isPresented: $showsDelete) {
            Button("Verwijder", role: .destructive) {
                controller.delete(journey)
                dismiss()
            }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Je ritten en tankbeurten blijven bewaard.")
        }
    }

    private func load(_ trips: [Trip]) async {
        var routes: [Route] = []
        for trip in trips { routes.append(await controller.route(of: trip.id)) }
        let all = routes
        loaded = await Task.detached {
            Loaded(lines: all.flatMap { $0.simplifiedSegments() }, profile: ElevationProfile(routes: all))
        }.value
    }

    @ViewBuilder
    private func mapSection(_ summary: JourneySummary) -> some View {
        // Pas tekenen als de lijnen er zijn, anders kiest de kaart zijn uitsnede te vroeg.
        if let loaded {
            let hasPlaces = !loaded.lines.isEmpty || summary.trips.contains { $0.start?.hasLocation == true || $0.end?.hasLocation == true }
            if hasPlaces {
                Section {
                    Button { showsMap = true } label: {
                        JourneyMap(lines: loaded.lines, trips: summary.trips, isInteractive: false)
                            .allowsHitTesting(false)
                            .frame(height: 260)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .accessibilityElement()
                    .accessibilityLabel("Kaart van de reis")
                    .accessibilityHint("Opent de kaart op het hele scherm")
                    .accessibilityAddTraits(.isButton)
                } footer: {
                    if loaded.lines.isEmpty { Text("Van deze ritten is geen route bewaard. Je ziet alleen vertrek en aankomst.") }
                }
            }
        }
    }

    private func figures(_ summary: JourneySummary) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                Tile(title: "Afstand", value: "\(Dutch.number(summary.km)) km",
                     caption: summary.trips.count == 1 ? "1 rit" : "\(summary.trips.count) ritten")
                Tile(title: "Rijtijd", value: Dutch.duration(summary.drivingSeconds), caption: "Zonder pauzes")
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private func costs(_ summary: JourneySummary) -> some View {
        Section {
            if !summary.fuelByCard { LabeledContent("Getankt", value: Dutch.euro(summary.fuelPaid)) }
            LabeledContent("Tol, vignet en parkeren", value: Dutch.euro(summary.expenseTotal))
            LabeledContent("Totaal", value: Dutch.euro(summary.total)).bold()
            if summary.fuelByCard {
                LabeledContent("Getankt met tankpas, niet in het totaal", value: Dutch.euro(summary.fuelPaid))
                    .foregroundStyle(Color.muted)
            }
            ForEach(summary.refuels) { RefuelRow(refuel: $0) }
            ForEach(summary.expenses) { expense in
                LabeledContent(expense.name.isEmpty ? expense.kind.label : expense.name, value: Dutch.euro(expense.amount))
            }
        } header: {
            Text("Kosten")
        } footer: {
            let missing = summary.refuelsWithoutAmount
            if summary.fuelByCard {
                Text("Brandstof via de tankpas telt niet mee als jouw kosten."
                     + (missing > 0 ? " Niet van elke tankbeurt is het bedrag bekend." : ""))
            } else if missing > 0 {
                Text("Bij \(missing == 1 ? "1 tankbeurt" : "\(missing) tankbeurten") ontbreekt het bedrag. Dat zit niet in het totaal.")
            } else if summary.refuels.isEmpty && summary.expenses.isEmpty {
                Text("Er zijn geen kosten ingevuld voor deze reis.")
            } else {
                Text("Alleen wat je zelf hebt ingevuld.")
            }
        }
    }

    @ViewBuilder
    private var elevation: some View {
        if let profile = loaded?.profile {
            Section {
                if let climb = profile.climb, let descent = profile.descent {
                    ElevationChart(samples: profile.samples)
                    LabeledContent("Stijgmeters, geschat", value: "\(Dutch.number(climb)) m")
                    LabeledContent("Daalmeters, geschat", value: "\(Dutch.number(descent)) m")
                } else {
                    Text("Hoogte onbekend")
                }
            } header: {
                Text("Hoogteprofiel")
            } footer: {
                if profile.climb == nil {
                    Text("Van deze ritten is geen hoogte bewaard. Nieuwe ritten bewaren die vanzelf, als de route aan staat.")
                } else if profile.isPartial {
                    Text("Van een deel van de route is de hoogte onbekend. Hoogte uit GPS is een schatting.")
                } else {
                    Text("Hoogte uit GPS is een schatting. Kleine verschillen tellen niet mee.")
                }
            }
        }
    }
}

private struct ElevationChart: View {
    let samples: [ElevationProfile.Sample]

    var body: some View {
        Chart(samples) { sample in
            LineMark(x: .value("Afstand in km", sample.km), y: .value("Hoogte in m", sample.meters),
                     series: .value("Stuk", sample.segment))
                .foregroundStyle(Color.pilot)
        }
        .chartXAxisLabel("km")
        .chartYAxisLabel("m")
        .frame(height: 180)
        .accessibilityLabel(label)
    }

    private var label: String {
        let heights = samples.map(\.meters)
        return "Hoogteprofiel, van \(Dutch.number(heights.min() ?? 0)) tot \(Dutch.number(heights.max() ?? 0)) meter"
    }
}

private struct JourneyMap: View {
    let lines: [[RoutePoint]]
    let trips: [Trip]
    let isInteractive: Bool

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: isInteractive ? .all : []) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                MapPolyline(coordinates: line.map(\.coordinate))
                    .stroke(Color.pilot, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let start = trips.first?.start?.coordinate ?? lines.first?.first?.coordinate {
                Marker("Vertrek", systemImage: "house.fill", coordinate: start).tint(.green)
            }
            if let end = trips.last?.end?.coordinate ?? lines.last?.last?.coordinate {
                Marker("Aankomst", systemImage: "flag.checkered", coordinate: end).tint(.red)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
    }
}
