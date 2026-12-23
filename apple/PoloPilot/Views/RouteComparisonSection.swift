import PoloCore
import SwiftUI

/// Vergelijk stations op je route, zonder zelf kilometers en minuten in te vullen.
struct RouteComparisonSection: View {
    let model: RouteComparison
    /// Uit het vak *Loont omrijden?*, zodat je ze daar kunt aanpassen.
    let liters: Double?
    let consumption: Double?
    let use: (FuelStation) -> Void
    @Environment(TripController.self) private var controller
    @Environment(FuelService.self) private var fuel
    @Environment(Settings.self) private var settings
    @State private var query = ""

    var body: some View {
        Section {
            destinationRows
            Button("Vergelijk stations op je route", systemImage: "arrow.triangle.branch") {
                model.compare(fuel.stations, grade: settings.grade, destination: settings.destination, using: controller)
            }
            .disabled(model.isBusy)
            if model.isBusy {
                HStack {
                    ProgressView("Bezig")
                    Spacer()
                    Button("Stop") { model.reset() }.buttonStyle(.borderless)
                }
            }
            if let message = model.message { Text(message).font(.subheadline) }
            results
        } header: {
            Text("Omrijden zonder invullen")
        } footer: {
            footer
        }
        // Nieuwe prijzen: de oude vergelijking klopt niet meer.
        .onChange(of: fuel.fetchedAt) { model.reset() }
    }

    @ViewBuilder private var destinationRows: some View {
        if let destination = settings.destination {
            LabeledContent("Bestemming", value: destination.address ?? "Gekozen plek")
            Button("Wis bestemming", systemImage: "xmark.circle") {
                settings.destination = nil
                model.reset()
            }
        } else {
            TextField("Bestemming", text: $query)
                .submitLabel(.search)
                .onSubmit { model.search(query) }
            Button("Zoek bestemming", systemImage: "magnifyingglass") { model.search(query) }
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || model.isBusy)
            Text("Zonder bestemming rekent de app heen en terug naar waar je nu bent.")
                .font(.caption).foregroundStyle(Color.muted)
        }
        ForEach(Array(model.choices.enumerated()), id: \.offset) { _, choice in
            Button(choice.address ?? "Gekozen plek") {
                settings.destination = choice
                query = ""
                model.reset()
            }
        }
    }

    @ViewBuilder private var results: some View {
        if let liters, let consumption {
            let rows = DetourRanking.rank(model.options, liters: liters, consumption: consumption)
            ForEach(rows) { row in
                ComparisonRow(row: row) { use(row.station) }
            }
            if !rows.isEmpty {
                Text("Gerekend met \(Dutch.number(liters)) liter en \(Dutch.number(consumption, decimals: 1)) l/100 km.")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        } else if !model.options.isEmpty {
            Text("Vul bij Loont omrijden? de liters en je verbruik in.").font(.subheadline)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.notes, id: \.self) { Text($0) }
            Text("Apple Kaarten krijgt je zoektekst, je vertrekpunt, de stations en je bestemming.")
            Text("Controleer zelf of een station open is en of het in je rijrichting ligt.")
        }
    }
}

private struct ComparisonRow: View {
    let row: DetourRanking.Row
    let use: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        Menu {
            row.station.actions(openURL: openURL, use: use)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(row.station.name).font(.headline).foregroundStyle(Color.primary)
                    Spacer()
                    if let price = row.station.price {
                        Text(Dutch.euro(price, decimals: 3)).font(.headline).monospacedDigit().foregroundStyle(Color.primary)
                    }
                }
                Text(detour).font(.subheadline).foregroundStyle(Color.muted)
                Text(outcome).font(.subheadline.bold()).foregroundStyle(Color.primary)
            }
            .multilineTextAlignment(.leading)
        }
    }

    private var detour: String {
        row.net == nil ? "Langs je route"
            : "\(Dutch.number(row.extraKm, decimals: 1)) km en \(Dutch.number(row.extraMinutes)) min extra"
    }

    private var outcome: String {
        guard let net = row.net else { return "Hiermee vergelijkt de app" }
        return net >= 0 ? "Je bespaart ongeveer \(Dutch.euro(net))" : "Kost ongeveer \(Dutch.euro(-net)) extra"
    }
}
