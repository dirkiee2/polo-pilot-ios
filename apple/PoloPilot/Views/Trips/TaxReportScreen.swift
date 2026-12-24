import PoloCore
import SwiftUI

/// Rittenrapport over een periode als PDF en CSV, met vooraf wat ontbreekt.
struct TaxReportScreen: View {
    @Environment(TripController.self) private var controller
    @State private var period = TripFilter.Period.year
    @State private var from = Date().addingTimeInterval(-30 * 86_400)
    @State private var to = Date()
    @State private var rate = ""
    @State private var brand = ""
    @State private var model = ""
    @State private var files: (pdf: URL, csv: URL)?
    @State private var isBusy = false
    @State private var failed = false

    var body: some View {
        let report = report
        Form {
            periodSection
            carSection
            if let report {
                checkSection(report)
                distanceSection(report)
                if controller.car.isCompanyCar { companySection(report) } else { allowanceSection(report) }
                fileSection(report)
            }
        }
        #if DEBUG
        // Voor de schermafdruk: het stuk over de auto van de zaak staat onderaan.
        .defaultScrollAnchor(Demo.screen == "rapport-lease" ? .bottom : .top)
        #endif
        .scrollDismissesKeyboard(.interactively)
        .nightBackground()
        .navigationTitle("Belastingrapport")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            brand = controller.car.brand ?? ""
            model = controller.car.model ?? ""
            rate = controller.car.kmRate.map { Dutch.number($0, decimals: 2) } ?? ""
        }
        .onChange(of: brand) { change { $0.brand = brand.isEmpty ? nil : brand } }
        .onChange(of: model) { change { $0.model = model.isEmpty ? nil : model } }
        .onChange(of: rate) { if rate.isEmpty || Dutch.decimal(rate) != nil { change { $0.kmRate = Dutch.decimal(rate) } } }
        .onChange(of: report) { files = nil }
    }

    private var rdw: VehicleDetails? { controller.vehicle.details(for: controller.car.plate) }

    private var report: TaxReport? {
        let car = controller.car
        guard let interval = period.interval(from: from, to: to, now: Date(), calendar: .current) else { return nil }
        let vehicle = TaxReport.Vehicle(brand: car.brand ?? rdw?.brand ?? "", model: car.model ?? rdw?.model ?? "",
                                        plate: LicensePlate.formatted(car.plate), availableFrom: car.availableFrom,
                                        availableUntil: car.availableUntil)
        return TaxReport(trips: controller.trips, vehicle: vehicle, interval: interval, refuels: controller.refuels, car: car,
                         activeSince: controller.active?.trip.startedAt)
    }

    private func change(_ edit: (inout Car) -> Void) {
        var car = controller.car
        edit(&car)
        controller.save(car)
    }

    private var periodSection: some View {
        Section {
            Picker("Periode", selection: $period) {
                ForEach([TripFilter.Period.year, .lastYear, .month, .custom], id: \.self) { Text($0.label) }
            }
            if period == .custom {
                DatePicker("Van", selection: $from, displayedComponents: .date)
                DatePicker("Tot en met", selection: $to, displayedComponents: .date)
            }
        }
    }

    private var carSection: some View {
        Section {
            LabeledContent("Merk") {
                TextField(rdw?.brand ?? "onbekend", text: $brand).multilineTextAlignment(.trailing).accessibilityLabel("Merk")
            }
            LabeledContent("Type") {
                TextField(rdw?.model ?? "onbekend", text: $model).multilineTextAlignment(.trailing).accessibilityLabel("Type")
            }
            LabeledContent("Kenteken", value: controller.car.plate.isEmpty ? "onbekend" : LicensePlate.formatted(controller.car.plate))
            date("Begin van beschikking bekend", "Beschikking vanaf", \.availableFrom)
            date("Auto ingeleverd", "Beschikking tot en met", \.availableUntil)
        } header: {
            Text("Auto")
        } footer: {
            Text("Het kenteken vul je in bij Instellingen, Mijn auto. De periode van beschikking is de tijd waarin je over de auto beschikt.")
        }
    }

    @ViewBuilder
    private func date(_ toggle: String, _ title: String, _ path: WritableKeyPath<Car, Date?> & Sendable) -> some View {
        let value = controller.car[keyPath: path]
        Toggle(toggle, isOn: Binding(get: { value != nil }, set: { on in change { $0[keyPath: path] = on ? Date() : nil } }))
        if let value {
            DatePicker(title, selection: Binding(get: { value }, set: { new in change { $0[keyPath: path] = new } }),
                       displayedComponents: .date)
        }
    }

    private func checkSection(_ report: TaxReport) -> some View {
        let incomplete = report.incompleteTrips
        return Section {
            if !report.missingVehicle.isEmpty {
                warning("Bij de auto ontbreekt: \(report.missingVehicle.joined(separator: ", ")).")
            }
            if !incomplete.isEmpty {
                NavigationLink {
                    IncompleteTripsScreen(ids: incomplete.map(\.id))
                } label: {
                    warning(incomplete.count == 1 ? "1 rit mist gegevens" : "\(incomplete.count) ritten missen gegevens")
                }
            }
            if !report.issues.isEmpty {
                NavigationLink(value: LogRoute.check) {
                    warning(report.issues.count == 1 ? "1 kilometerstand sluit niet aan" : "\(report.issues.count) kilometerstanden sluiten niet aan")
                }
            }
            if report.trips.isEmpty {
                Text("Geen ritten in deze periode.")
            } else if report.missingVehicle.isEmpty && incomplete.isEmpty && report.issues.isEmpty {
                Label("Er ontbreekt niets en de standen sluiten aan.", systemImage: "checkmark.circle.fill")
            }
        } header: {
            Text("Controle")
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warning)
    }

    private func distanceSection(_ report: TaxReport) -> some View {
        Section {
            LabeledContent("Zakelijk", value: "\(Dutch.number(report.businessKm)) km")
            LabeledContent("Privé", value: "\(Dutch.number(report.personalKm)) km")
            LabeledContent("Waarvan privé omgereden", value: "\(Dutch.number(report.detourKm, decimals: 1)) km")
            LabeledContent("Totaal", value: "\(Dutch.number(report.totalKm)) km")
        } header: {
            Text("\(report.trips.count) ritten")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if report.tripsWithoutOdometer > 0 {
                    Text("Bij \(report.tripsWithoutOdometer) van deze ritten is de afstand niet van de kilometerteller, maar een schatting uit GPS of zelf ingevuld.")
                }
                if !report.estimates.isEmpty {
                    Text("In het rapport is een stand met ± een schatting volgens GPS, vanaf je laatste echte kilometerstand.")
                }
            }
        }
    }

    private func allowanceSection(_ report: TaxReport) -> some View {
        Section {
            NumberField(title: "Tarief per km", text: $rate, unit: "€")
            if rate.isEmpty {
                Button("Neem € 0,25 over") { rate = "0,25" }
            }
            if let value = controller.car.kmRate {
                LabeledContent("Bedrag voor deze periode", value: Dutch.euro(report.businessKm * value))
            }
        } header: {
            Text("Zakelijk in je eigen auto")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Zakelijke kilometers keer je eigen tarief. In 2026 is maximaal € 0,25 per kilometer onbelast (bron: Belastingdienst, 2026). Dit is geen belastingadvies.")
                Link("Lees dit bij de Belastingdienst", destination: URL(string: "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/prive/auto_en_vervoer/u_reist_naar_uw_werk/eigen_vervoer/u_reist_met_eigen_vervoer_naar_uw_werk")!)
            }
        }
    }

    /// Met een auto van de zaak geldt er geen bedrag per kilometer, wel de grens voor privé.
    private func companySection(_ report: TaxReport) -> some View {
        let calendar = Calendar.current
        let year = controller.car.watchesPersonalLimit ? PersonalUse.wholeYear(report.interval, calendar: calendar) : nil
        let use = year.map { PersonalUse(trips: controller.trips, year: $0, car: controller.car, calendar: calendar) }
        return Section {
            if let use {
                LabeledContent("Privé", value: use.text)
                StatusLabel(status: use.status, text: use.statusText)
            }
        } header: {
            Text("Auto van de zaak")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Woon-werkverkeer telt bij een auto van de zaak als zakelijke rit. Bewaar je rittenregistratie tot 5 jaar na afloop van het jaar, ook als je van werkgever wisselt (bron: Belastingdienst). Dit is geen belastingadvies.")
                Link("Lees dit bij de Belastingdienst", destination: URL(string: "https://www.belastingdienst.nl/wps/wcm/connect/nl/auto-van-de-werkgever/content/hoe-houd-ik-een-sluitende-rittenregistratie-bij")!)
            }
        }
    }

    private func fileSection(_ report: TaxReport) -> some View {
        Section {
            Button("Maak het rapport") { make(report) }
                .disabled(isBusy || report.trips.isEmpty)
            if isBusy { ProgressView() }
            if let files {
                ShareLink(item: files.pdf) { Label("Deel de PDF", systemImage: "doc.richtext") }
                ShareLink(item: files.csv) { Label("Deel de CSV", systemImage: "tablecells") }
            }
            if failed {
                Text("Het rapport maken lukt niet. Controleer de vrije ruimte op je iPhone.").foregroundStyle(Color.warning)
            }
        } footer: {
            Text("Je blijft zelf verantwoordelijk voor een juiste en sluitende rittenregistratie. Controleer het rapport voordat je het gebruikt.")
        }
    }

    private func make(_ report: TaxReport) {
        isBusy = true
        failed = false
        files = nil
        Task {
            do {
                files = try await Task.detached { try ReportPDF.files(for: report) }.value
            } catch {
                failed = true
            }
            isBusy = false
        }
    }
}

/// De ritten waar iets aan ontbreekt, met wat er ontbreekt.
private struct IncompleteTripsScreen: View {
    @Environment(TripController.self) private var controller
    let ids: [UUID]

    var body: some View {
        let trips = controller.trips.filter { ids.contains($0.id) && !TaxReport.missingFields($0).isEmpty }
        List(trips) { trip in
            NavigationLink(value: LogRoute.trip(trip.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Dutch.day(trip.startedAt)), \(Dutch.clock(trip.startedAt))").font(.headline)
                    Text("Ontbreekt: \(TaxReport.missingFields(trip).joined(separator: ", "))")
                        .font(.subheadline).foregroundStyle(Color.muted)
                }
            }
        }
        .overlay {
            if trips.isEmpty { ContentUnavailableView("Alles is ingevuld", systemImage: "checkmark.circle") }
        }
        .nightBackground()
        .navigationTitle("Aanvullen")
        .navigationBarTitleDisplayMode(.inline)
    }
}
