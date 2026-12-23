import MapKit
import PoloCore
import SwiftUI

struct TripScreen: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        NavigationStack {
            if let active = controller.active {
                // Tijden lopen door, ook als er geen nieuw GPS-punt is.
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    ActiveTripView(active: active, now: context.date)
                }
                .navigationTitle(active.pausedAt == nil ? "Onderweg" : "Pauze")
            } else {
                StartTripView()
            }
        }
    }
}

// MARK: - Vertrek

private struct StartTripView: View {
    @Environment(TripController.self) private var controller
    @Environment(Settings.self) private var settings
    @State private var purpose = TripPurpose.personal
    @State private var odometer = ""
    /// De door de app ingevulde stand, om hem als schatting te kunnen benoemen.
    @State private var suggestion = ""
    @State private var range = ""
    @State private var stop = ""
    @State private var stopName = ""

    var body: some View {
        Form {
            Section {
                NumberField(title: "Actieradius", text: $range, unit: "km")
                NumberField(title: "Kilometerstand", text: $odometer, unit: "km", whole: true)
            } header: {
                Text("Van het dashboard")
            } footer: {
                Text(!suggestion.isEmpty && odometer == suggestion
                     ? "De kilometerstand is een schatting. Controleer met je dashboard."
                     : "Mag je leeg laten. Zonder actieradius zie je geen bereik.")
            }
            StopSection(stop: $stop, stopName: $stopName, rangeKm: Dutch.decimal(range), reserveKm: Double(settings.reserveKm))
            Section {
                Picker("Soort rit", selection: $purpose) {
                    ForEach(TripPurpose.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Button(action: start) {
                    Label("Start rit", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity)
                }
                .foregroundStyle(Color.night)
                .listRowBackground(Color.pilot.opacity(input == nil ? 0.4 : 1))
                .disabled(input == nil)
            } footer: {
                Text("Pauze na \(Dutch.duration(Double(settings.breakMinutes) * 60)), reserve \(settings.reserveKm) km. Vul alleen iets in als je stilstaat.")
            }
            if let last = controller.trips.first, let spot = last.end, spot.coordinate != nil { ParkedCar(spot: spot, since: last.endedAt) }
        }
        .nightBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Polo Pilot")
        .onAppear {
            // Ververs een eerder voorstel, bijvoorbeeld na een tankbeurt. Eigen invoer blijft staan.
            guard odometer.isEmpty || odometer == suggestion, let estimate = controller.suggestedOdometer else { return }
            suggestion = String(estimate)
            odometer = suggestion
        }
    }

    private var input: TripStart? {
        TripStart(purpose: purpose, odometer: odometer, range: range, stop: stop, stopName: stopName)
    }

    private func start() {
        if let input { controller.start(input) }
    }
}

/// Waar de vorige rit eindigde, staat de auto.
private struct ParkedCar: View {
    @Environment(TripController.self) private var controller
    let spot: Place
    let since: Date?

    var body: some View {
        Section("Waar staat de auto?") {
            Button {
                spot.walk()
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Loop naar de auto").font(.headline)
                        Text(PlaceRules.label(spot, in: controller.places) ?? "Laatste plek volgens GPS").font(.subheadline).foregroundStyle(Color.muted)
                        if let since { Text("Sinds \(Dutch.day(since)), \(Dutch.clock(since))").font(.caption).foregroundStyle(Color.muted) }
                    }
                } icon: {
                    Image(systemName: "parkingsign.circle.fill")
                }
            }
        }
    }
}

/// Invoer van de volgende stop, met direct het antwoord op "haal ik de stop?".
struct StopSection: View {
    @Binding var stop: String
    @Binding var stopName: String
    let rangeKm: Double?
    let reserveKm: Double

    var body: some View {
        Section {
            NumberField(title: "Afstand over de weg", text: $stop, unit: "km")
            TextField("Naam, bijvoorbeeld een rustplaats", text: $stopName)
            if let rangeKm, let stopKm = Dutch.decimal(stop) {
                MarginLabel(margin: StopCheck.margin(rangeKm: rangeKm, stopKm: stopKm, reserveKm: reserveKm), reserveKm: reserveKm)
            }
        } header: {
            Text("Volgende stop")
        } footer: {
            Text("De afstand zie je in je navigatie.")
        }
    }
}

struct MarginLabel: View {
    let margin: Double
    let reserveKm: Double

    var body: some View {
        let short = StopCheck.isTooFar(margin: margin)
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(short ? "Kies een eerdere stop" : "Je haalt de stop").font(.headline)
                Text(short
                     ? "Je komt \(Dutch.number(-margin)) km tekort om \(Dutch.number(reserveKm)) km reserve te houden."
                     : "Naast \(Dutch.number(reserveKm)) km reserve blijft er ongeveer \(Dutch.number(margin.rounded(.down))) km over.")
                    .font(.subheadline)
            }
        } icon: {
            Image(systemName: short ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(short ? Color.warning : .green)
        }
    }
}

// MARK: - Onderweg

private enum TripSheet: Identifiable {
    case resume, update, finish, refuel
    var id: Self { self }
}

private struct ActiveTripView: View {
    @Environment(TripController.self) private var controller
    let active: ActiveTrip
    let now: Date
    @State private var sheet: TripSheet?

    var body: some View {
        let status = TripStatus(active, at: now)
        ScrollView {
            VStack(spacing: 16) {
                headline(status)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 16) {
                    Tile(title: "Gereden", value: status.kmText, caption: active.trip.hasGap ? "GPS, deels geschat" : "GPS")
                    Tile(title: "Rijtijd", value: Dutch.duration(active.trip.drivingSeconds(at: active.pausedAt ?? now)),
                         caption: "Vertrek \(Dutch.clock(active.trip.startedAt))")
                    Tile(title: "Bereik", value: status.rangeText ?? "–",
                         caption: active.range.map { "Schatting sinds \(Dutch.clock($0.time))" } ?? "Niet ingevuld")
                    Tile(title: status.stopName ?? "Volgende stop", value: status.stopKm.map { "\($0) km" } ?? "–", caption: marginText)
                }
                if !controller.hasLocationAccess || !controller.isPrecise { LocationWarning() }
                HStack(spacing: 16) {
                    secondary("Bijwerken", "gauge.with.needle", .update).accessibilityLabel("Bereik of stop bijwerken")
                    secondary("Getankt", "fuelpump.fill", .refuel)
                }
            }
            .padding()
        }
        .background(Color.night)
        .safeAreaBar(edge: .bottom) { actions }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .resume: RangeSheet(active: active, resumes: true)
            case .update: RangeSheet(active: active, resumes: false)
            case .finish: FinishSheet(active: active)
            case .refuel: RefuelSheet()
            }
        }
    }

    private func secondary(_ title: String, _ symbol: String, _ target: TripSheet) -> some View {
        Button { sheet = target } label: {
            Label(title, systemImage: symbol)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.card, in: .rect(cornerRadius: 20))
                .contentShape(.rect)
        }
    }

    private func headline(_ status: TripStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: status.symbol).font(.largeTitle).foregroundStyle(status.accent).accessibilityHidden(true)
            Text(status.headline()).font(.largeTitle.bold()).minimumScaleFactor(0.7)
            Text(subline(status)).font(.title3).foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(status.accent.opacity(0.16), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }

    private func subline(_ status: TripStatus) -> String {
        if let pausedAt = active.pausedAt { return "\(Dutch.duration(now.timeIntervalSince(pausedAt))) rust. Even de benen strekken." }
        let driven = "Je rijdt \(Dutch.duration(now.timeIntervalSince(active.legStartedAt))) zonder pauze"
        return now < active.breakDueAt ? driven + ", nog \(Dutch.duration(active.breakDueAt.timeIntervalSince(now)))." : driven + "."
    }

    private var marginText: String {
        guard let margin = active.marginKm else { return active.stopKm == nil ? "Geen stop gepland" : "Vul je actieradius in" }
        return StopCheck.isTooFar(margin: margin) ? "\(Dutch.number(-margin)) km tekort" : "\(Dutch.number(margin.rounded(.down))) km marge"
    }

    private var actions: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 12) {
                Button("Afronden", systemImage: "flag.checkered") { sheet = .finish }
                    .buttonStyle(.glass)
                Button {
                    if active.pausedAt == nil { controller.setBreak(true) } else { sheet = .resume }
                } label: {
                    Label(active.pausedAt == nil ? "Pauze" : "Verder rijden",
                          systemImage: active.pausedAt == nil ? "pause.fill" : "play.fill")
                        .foregroundStyle(Color.night)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }
            .font(.headline)
            .controlSize(.extraLarge)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

struct Tile: View {
    let title: String
    let value: String
    let caption: String
    var status: DueStatus?
    var statusText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Color.muted)
            Text(value).font(.title.bold()).monospacedDigit().contentTransition(.numericText())
            Text(caption).font(.caption).foregroundStyle(Color.muted)
            if let status { StatusLabel(status: status, text: statusText) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // Vult de rij van het raster, zodat tegels naast elkaar even hoog zijn.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .background(Color.card, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

private struct LocationWarning: View {
    @Environment(TripController.self) private var controller
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(controller.hasLocationAccess ? "Exacte locatie staat uit" : "Geen toegang tot je locatie", systemImage: "location.slash.fill")
                .font(.headline)
                .foregroundStyle(Color.warning)
            Text("De app telt nu geen kilometers en trekt niets af van je bereik.").font(.subheadline)
            Button("Open Instellingen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.card, in: .rect(cornerRadius: 20))
    }
}

// MARK: - Invoerschermen

private struct RangeSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    let active: ActiveTrip
    let resumes: Bool
    @State private var range = ""
    @State private var stop: String
    @State private var stopName: String

    init(active: ActiveTrip, resumes: Bool) {
        self.active = active
        self.resumes = resumes
        _stop = State(initialValue: active.stopKm.map { String(Int($0.rounded(.up))) } ?? "")
        _stopName = State(initialValue: active.stopKm == nil ? "" : active.stopName ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(title: "Actieradius nu", text: $range, unit: "km")
                } header: {
                    Text("Van het dashboard")
                } footer: {
                    Text(active.rangeKm.map { "Leeg laten houdt de schatting van \(Dutch.number(max(0, $0))) km aan. Vul na het tanken de nieuwe stand in." }
                         ?? "Vul na het tanken de nieuwe stand in.")
                }
                StopSection(stop: $stop, stopName: $stopName, rangeKm: Dutch.decimal(range) ?? active.rangeKm, reserveKm: active.plan.reserveKm)
            }
            .navigationTitle(resumes ? "Verder rijden" : "Bijwerken")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(resumes ? "Rijden" : "Bewaar") {
                        controller.update(rangeKm: Dutch.decimal(range), stopKm: Dutch.decimal(stop), stopName: stopName.isEmpty ? nil : stopName)
                        if resumes { controller.setBreak(false) }
                        dismiss()
                    }
                    .disabled((!range.isEmpty && Dutch.decimal(range) == nil) || (!stop.isEmpty && Dutch.decimal(stop) == nil))
                }
            }
        }
    }
}

private struct FinishSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    let active: ActiveTrip
    @State private var odometer = ""
    /// Verbeterde stand bij vertrek. Alleen in beeld als de eindstand lager is, want dan was de schatting te hoog.
    @State private var departure = ""
    @State private var consumption = ""
    @State private var price = ""
    @State private var confirmsDiscard = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(title: "Kilometerstand", text: $odometer, unit: "km", whole: true)
                    // Een schatting komt alleen na een tik in het veld, nooit vanzelf.
                    if odometer.isEmpty, let estimate = usableEstimate {
                        Button("Gebruik schatting: \(Dutch.number(Double(estimate))) km") { odometer = String(estimate) }
                    }
                    if odometerIsLow {
                        NumberField(title: "Stand bij vertrek", text: $departure, unit: "km", whole: true)
                    }
                    NumberField(title: "Gemiddeld verbruik", text: $consumption, unit: "l/100 km")
                    NumberField(title: "Literprijs", text: $price, unit: "€")
                } header: {
                    Text("Van het dashboard")
                } footer: {
                    Text(odometerIsLow
                         ? "Deze stand is lager dan bij vertrek (\(Dutch.number(Double(active.trip.startOdometer ?? 0))) km). Verbeter een van beide. Volgens GPS reed je \(Dutch.number(active.trip.gpsMeters / 1000)) km."
                         : "Alles mag leeg blijven en is later aan te passen. Volgens GPS reed je \(Dutch.number(active.trip.gpsMeters / 1000)) km.")
                }
                Section {
                    LabeledContent("Aankomst", value: Dutch.clock(active.arrival(at: Date())))
                }
                Section {
                    Button("Rit weggooien", role: .destructive) { confirmsDiscard = true }
                        .confirmationDialog("Deze rit weggooien?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                            Button("Weggooien", role: .destructive) {
                                dismiss()
                                controller.discard()
                            }
                        } message: {
                            Text("De rit komt dan niet in je rittenregistratie.")
                        }
                }
            }
            .onAppear {
                // De prijs van de laatste tankbeurt is meestal nog wat er in de tank zit.
                if price.isEmpty, let last = controller.refuels.first?.pricePerLiter { price = Dutch.number(last, decimals: 3) }
            }
            .navigationTitle("Rit afronden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar") {
                        dismiss()
                        controller.finish(odometer: Dutch.whole(odometer), startOdometer: odometerIsLow ? Dutch.whole(departure) : nil,
                                          consumption: Dutch.decimal(consumption), price: Dutch.decimal(price))
                    }
                    .disabled(!isValid)
                }
            }
        }
    }

    private var usableEstimate: Int? {
        controller.estimatedOdometer.flatMap { $0 >= active.trip.startOdometer ?? 0 ? $0 : nil }
    }

    private var odometerIsLow: Bool {
        guard let start = active.trip.startOdometer, let end = Dutch.whole(odometer) else { return false }
        return end < start
    }

    private var departureIsValid: Bool {
        guard odometerIsLow, let end = Dutch.whole(odometer) else { return true }
        return Dutch.whole(departure).map { $0 <= end } ?? false
    }

    private var isValid: Bool {
        departureIsValid && (odometer.isEmpty || Dutch.whole(odometer) != nil)
            && (consumption.isEmpty || Dutch.decimal(consumption) != nil) && (price.isEmpty || Dutch.decimal(price) != nil)
    }
}

/// Getalinvoer die een onleesbare waarde meteen aanwijst.
/// Tekstveld met een vaste naam ervoor. Anders zie je na het invullen niet meer wat het is.
struct TextRow: View {
    let title: String
    @Binding var text: String

    var body: some View {
        LabeledContent(title) {
            TextField("–", text: $text).multilineTextAlignment(.trailing).accessibilityLabel(title)
        }
    }
}

struct NumberField: View {
    let title: String
    @Binding var text: String
    let unit: String
    var whole = false

    var body: some View {
        let isWrong = !text.isEmpty && (whole ? Dutch.whole(text) == nil : Dutch.decimal(text) == nil)
        LabeledContent {
            HStack(spacing: 4) {
                TextField("–", text: $text)
                    .keyboardType(whole ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .accessibilityLabel("\(title) in \(unit)")
                Text(unit).foregroundStyle(Color.muted).accessibilityHidden(true)
            }
        } label: {
            Text(title)
            if isWrong { Text("Geen geldig getal").foregroundStyle(Color.warning) }
        }
    }
}
