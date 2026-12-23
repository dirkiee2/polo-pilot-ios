import PoloCore
import SwiftUI
import UniformTypeIdentifiers

/// Proef: gegevens van de auto uit ZIP-bestanden van het EU Data Act-portaal. De app vraagt nooit om je wachtwoord.
struct CarDataScreen: View {
    @Environment(TripController.self) private var controller
    @State private var result: PortalImport.Result?
    @State private var isImporting = false
    @State private var isReading = false
    @State private var messages: [String] = []
    /// Wat je net hebt overgenomen, of waarom dat niet kon.
    @State private var notes: [String: String] = [:]

    var body: some View {
        List {
            // Is er iets gelezen, dan staat dat bovenaan en de uitleg onderaan.
            if result == nil { steps }
            importSection
            if let result {
                if !result.values.isEmpty {
                    found(result.values)
                    share(result)
                } else if isUnknown(result) {
                    unknown(result)
                }
                steps
            }
        }
        .nightBackground()
        .navigationTitle("Autodata (proef)")
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.zip], allowsMultipleSelection: true) { choice in
            if case .success(let urls) = choice, !urls.isEmpty { Task { await load(urls) } }
        }
        #if DEBUG
        .onAppear {
            if Demo.screen == "autodata" {
                let demo = PortalImport.Result(values: Demo.carData(now: Date()), files: [], fields: ["fuel_level_current_level", "mileage"],
                                               total: 5, empty: 3)
                result = demo
                messages = Self.messages(for: demo)
            }
        }
        #endif
    }

    private var steps: some View {
        Section {
            Text("1. Open het portaal van Volkswagen in je browser en log daar in.")
            Text("2. Bevestig dat jij de auto gebruikt en vraag de gegevens aan.")
            Text("3. Wacht tot er bestanden klaarstaan. Dat kan even duren.")
            Text("4. Download een ZIP en bewaar die in Bestanden.")
            Text("5. Kies die ZIP op dit scherm. Meer tegelijk mag ook.")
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
            Button("Kies ZIP-bestanden", systemImage: "doc.zipper") { isImporting = true }.disabled(isReading)
            if isReading { ProgressView("Lezen") }
            ForEach(messages, id: \.self) { Text($0).foregroundStyle(Color.warning) }
        }
    }

    private func found(_ values: CarData) -> some View {
        Section {
            if let odometer = values.odometer { odometerRow(odometer) }
            if values.fuelPercent != nil || values.rangeKm != nil { fuelRows(values) }
            serviceRow("Inspectiebeurt", km: values.inspectionKm, days: values.inspectionDays, values: values)
            serviceRow("Olie verversen", km: values.oilKm, days: values.oilDays, values: values)
        } header: {
            Text("Gevonden")
        } footer: {
            Text("Er verandert pas iets als je op Neem over tikt. Na een nieuwe tankbeurt rekent de app weer met je tankbeurten.")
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

    private func fuelRows(_ values: CarData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let fuel = values.fuelPercent { row("Tankinhoud", "\(fuel.value)%", fuel.measuredAt) }
            if let range = values.rangeKm { row("Actieradius", "\(Dutch.number(Double(range.value))) km", range.measuredAt) }
            if let measurement = values.fuelMeasurement {
                adopt("tank") { note(for: controller.adoptFuel(measurement)) }
            } else {
                Text("Zonder meetmoment neemt de app dit niet over.").font(.caption).foregroundStyle(Color.muted)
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
            if CarData.Reading(0, at: measuredAt).isStale(at: Date()) {
                Text("Verouderd").font(.caption.bold()).foregroundStyle(Color.warning)
            }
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

    private func names(_ result: PortalImport.Result) -> String {
        (["Bestanden:"] + result.files + ["Velden:"] + result.fields).joined(separator: "\n")
    }

    private func share(_ result: PortalImport.Result) -> some View {
        Section {
            ShareLink(item: names(result)) { Label("Deel de veldnamen", systemImage: "square.and.arrow.up") }
        } footer: {
            Text("Alleen namen, geen waarden.")
        }
    }

    /// Er stond iets in de bestanden, maar de app herkent er niets van.
    private func isUnknown(_ result: PortalImport.Result) -> Bool {
        !result.differentCars && result.total > result.empty + result.unreadable + result.tooLarge
    }

    private func unknown(_ result: PortalImport.Result) -> some View {
        let names = names(result)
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

    private func note(for outcome: TripController.FuelAdoption) -> String {
        switch outcome {
        case .adopted: "Overgenomen."
        case .refuelled(let date): "Niet overgenomen: je hebt na deze meting getankt, op \(Dutch.day(date)) om \(Dutch.clock(date))."
        case .older: "Niet overgenomen: je nam al een nieuwere meting over."
        case .failed: "Bewaren lukt niet."
        }
    }

    private static func messages(for result: PortalImport.Result) -> [String] {
        if result.differentCars { return ["Deze bestanden zijn van verschillende auto's. Er is niets overgenomen."] }
        return PortalData.notices(total: result.total, empty: result.empty, unreadable: result.unreadable, tooLarge: result.tooLarge)
    }

    private static func left(_ value: Int, _ unit: String) -> String {
        value < 0 ? "\(Dutch.number(Double(-value))) \(unit) te laat" : "nog \(Dutch.number(Double(value))) \(unit)"
    }

    private func load(_ urls: [URL]) async {
        messages = []
        result = nil
        notes = [:]
        isReading = true
        defer { isReading = false }
        do {
            let found = try await Task.detached { try PortalImport.read(urls) }.value
            result = found
            messages = Self.messages(for: found)
        } catch PortalImport.Failure.tooMany {
            messages = ["Kies hooguit \(PortalImport.maxArchives) bestanden tegelijk."]
        } catch {
            messages = ["Samen zijn deze bestanden te groot. Kies er minder tegelijk."]
        }
    }
}
