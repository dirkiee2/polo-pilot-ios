import PoloCore
import SwiftUI
import UniformTypeIdentifiers

/// Proef: gegevens van de auto uit een ZIP van het EU Data Act-portaal. De app vraagt nooit om je wachtwoord.
struct CarDataScreen: View {
    @Environment(TripController.self) private var controller
    @State private var result: PortalImport.Result?
    @State private var isImporting = false
    @State private var isReading = false
    @State private var message: String?
    /// Wat je net hebt overgenomen, of waarom dat niet kon.
    @State private var notes: [String: String] = [:]

    var body: some View {
        List {
            steps
            importSection
            if let result {
                if result.values.isEmpty { unknown(result) } else { found(result.values) }
            }
        }
        .nightBackground()
        .navigationTitle("Autodata (proef)")
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.zip]) { choice in
            if case .success(let url) = choice { Task { await load(url) } }
        }
        #if DEBUG
        .onAppear {
            if Demo.screen == "autodata" { result = PortalImport.Result(values: Demo.carData(now: Date()), files: [], fields: []) }
        }
        #endif
    }

    private var steps: some View {
        Section {
            Text("1. Open het portaal van Volkswagen in je browser en log daar in.")
            Text("2. Bevestig dat jij de auto gebruikt en vraag de gegevens aan.")
            Text("3. Wacht tot er bestanden klaarstaan. Dat kan even duren.")
            Text("4. Download een ZIP en bewaar die in Bestanden.")
            Text("5. Kies die ZIP hieronder.")
            if let url = URL(string: "https://eu-data-act.vwgroup-datahub.com/de/en/eu-data-act.html") {
                Link("Naar het portaal", destination: url)
            }
        } header: {
            Text("Zo werkt het")
        } footer: {
            Text("Dit is een proef. Niet elke auto levert gegevens. De app vraagt nooit om je wachtwoord en bewaart je chassisnummer niet.")
        }
    }

    private var importSection: some View {
        Section {
            Button("Kies de ZIP", systemImage: "doc.zipper") { isImporting = true }.disabled(isReading)
            if isReading { ProgressView("Lezen") }
            if let message { Text(message).foregroundStyle(Color.warning) }
        }
    }

    private func found(_ values: CarData) -> some View {
        Section {
            if let odometer = values.odometer { odometerRow(odometer) }
            if let fuel = values.fuelPercent {
                row("Tankinhoud", "\(fuel.value)%", fuel.measuredAt)
            }
            serviceRow("Inspectiebeurt", km: values.inspectionKm, days: values.inspectionDays, values: values)
            serviceRow("Olie verversen", km: values.oilKm, days: values.oilDays, values: values)
        } header: {
            Text("Gevonden")
        } footer: {
            Text("Er verandert pas iets als je op Neem over tikt. De tankinhoud zie je alleen; de app rekent met je tankbeurten.")
        }
    }

    private func odometerRow(_ reading: CarData.Reading) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Kilometerstand", "\(Dutch.number(Double(reading.value))) km", reading.measuredAt)
            if let date = reading.measuredAt {
                adopt("stand") { note(for: controller.adoptOdometer(reading.value, at: date)) }
            } else {
                Text("Zonder meetmoment neemt de app de stand niet over.").font(.caption).foregroundStyle(Color.muted)
            }
        }
    }

    @ViewBuilder private func serviceRow(_ title: String, km: CarData.Reading?, days: CarData.Reading?, values: CarData) -> some View {
        if km != nil || days != nil {
            let plan = values.nextService(km: km, days: days, calendar: .current)
            let left = [km.map { Self.left($0.value, "km") }, days.map { Self.left($0.value, $0.value.magnitude == 1 ? "dag" : "dagen") }]
                .compactMap { $0 }
            VStack(alignment: .leading, spacing: 8) {
                row(title, left.joined(separator: " · "), km?.measuredAt ?? days?.measuredAt)
                if plan != ServicePlan() {
                    let parts = [plan.km.map { "bij \(Dutch.number(Double($0))) km" }, plan.date.map { "op \(Dutch.day($0))" }].compactMap { $0 }
                    Text("Volgende beurt: \(parts.joined(separator: " of "))").font(.subheadline)
                    adopt(title) { controller.adoptService(plan) ? "Overgenomen als volgende beurt." : "Bewaren lukt niet." }
                }
            }
        }
    }

    private func row(_ title: String, _ value: String, _ measuredAt: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(title, value: value)
            Text(measuredAt.map { "Gemeten op \(Dutch.day($0)) om \(Dutch.clock($0))" } ?? "Meetmoment onbekend")
                .font(.caption).foregroundStyle(Color.muted)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func adopt(_ key: String, _ action: @escaping () -> String) -> some View {
        if let note = notes[key] {
            Text(note).font(.subheadline)
        } else {
            Button("Neem over") { notes[key] = action() }
                // Zonder stijl reageert de hele regel van de lijst.
                .buttonStyle(.borderless)
        }
    }

    private func unknown(_ result: PortalImport.Result) -> some View {
        let names = (["Bestanden:"] + result.files + ["Velden:"] + result.fields).joined(separator: "\n")
        return Section {
            Text("De app herkent in dit bestand niets. Er is niets veranderd.")
            ShareLink(item: names) { Label("Deel de namen", systemImage: "square.and.arrow.up") }
            Text(names).font(.caption.monospaced()).textSelection(.enabled)
        } header: {
            Text("Onbekend bestand")
        } footer: {
            Text("Dit zijn alleen namen, geen waarden. Geef ze door, dan kan de app het leren lezen.")
        }
    }

    private func note(for outcome: TripController.Adoption) -> String {
        switch outcome {
        case .adopted: "Overgenomen."
        case .lower(let known): "Niet overgenomen: je noteerde al \(Dutch.number(Double(known))) km."
        case .older: "Niet overgenomen: je hebt na deze meting al een stand genoteerd."
        case .failed: "Bewaren lukt niet."
        }
    }

    private static func left(_ value: Int, _ unit: String) -> String {
        value < 0 ? "\(Dutch.number(Double(-value))) \(unit) te laat" : "nog \(Dutch.number(Double(value))) \(unit)"
    }

    private func load(_ url: URL) async {
        message = nil
        result = nil
        notes = [:]
        isReading = true
        defer { isReading = false }
        do {
            // Het portaal geeft zo een bestand als er niets te melden is.
            guard !url.lastPathComponent.hasSuffix("_no_content_found.zip") else {
                message = "In dit bestand zitten geen gegevens. Kies een ander bestand van het portaal."
                return
            }
            result = try await Task.detached { try PortalImport.read(url) }.value
        } catch Zip.Failure.tooLarge {
            message = "Dit bestand is te groot."
        } catch {
            message = "Deze ZIP is niet te lezen."
        }
    }
}
