import PoloCore
import SwiftUI

/// Een tankbeurt invullen vanaf de bon, of een eerdere aanpassen.
struct RefuelSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    private let original: Refuel?
    @State private var date: Date
    @State private var liters: String
    @State private var total: String
    @State private var odometer: String
    @State private var range = ""
    @State private var isFull: Bool
    @State private var missedPrevious: Bool
    @State private var station: String
    @State private var place: Place?
    /// Door de app gevonden naam. Alleen die mag de app zelf weer weghalen.
    @State private var foundName: String?
    /// Wat de laatste scan van de bon opleverde.
    @State private var receipt: Receipt?

    init(_ refuel: Refuel? = nil) {
        original = refuel
        _date = State(initialValue: refuel?.date ?? Date())
        _liters = State(initialValue: refuel.map { Self.input($0.liters) } ?? "")
        _total = State(initialValue: refuel?.total.map(Self.input) ?? "")
        _odometer = State(initialValue: refuel?.odometer.map(String.init) ?? "")
        _isFull = State(initialValue: refuel?.isFull ?? true)
        _missedPrevious = State(initialValue: refuel?.missedPrevious ?? false)
        _station = State(initialValue: refuel?.station ?? "")
        _place = State(initialValue: refuel?.place)
    }

    var body: some View {
        NavigationStack {
            Form {
                if original == nil { ReceiptSection(receipt: receipt, read: { apply($0) }) }
                Section {
                    NumberField(title: "Getankt", text: $liters, unit: "l")
                    NumberField(title: "Betaald", text: $total, unit: "€")
                    if let price = Self.pricePerLiter(liters, total) { LabeledContent("Literprijs", value: Dutch.euro(price, decimals: 3)) }
                    Toggle("Tank helemaal vol", isOn: $isFull)
                } header: {
                    Text("Van de bon")
                }
                Section {
                    NumberField(title: "Kilometerstand", text: $odometer, unit: "km", whole: true)
                    if controller.active != nil, original == nil { NumberField(title: "Nieuwe actieradius", text: $range, unit: "km") }
                } header: {
                    Text("Van het dashboard")
                } footer: {
                    Text(odometerHint)
                }
                Section {
                    TextField("Tankstation", text: $station)
                    if let address = place?.address { Text(address).font(.subheadline).foregroundStyle(Color.muted) }
                    DatePicker("Moment", selection: $date, in: ...Date())
                }
                if controller.refuels.contains(where: { $0.id != original?.id }) {
                    Section {
                        Toggle("Vorige keer niet genoteerd", isOn: $missedPrevious)
                    } footer: {
                        Text("Zet dit aan als je tussendoor hebt getankt zonder het in te vullen. Dan rekent de app geen verkeerd verbruik uit.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(original == nil ? "Getankt" : "Tankbeurt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Bewaar", action: save).disabled(!isValid) }
            }
        }
        .task {
            guard original == nil, place == nil, let found = await controller.stationHere(), isNow else { return }
            place = found.place
            if station.isEmpty {
                station = found.name
                foundName = found.name
            }
        }
        #if DEBUG
        .onAppear { if Demo.screen == "bon" { apply(Demo.receipt(now: Date())) } }
        #endif
        .onChange(of: date) {
            // Een bon die je later invult, hoort niet bij de plek waar je nu bent.
            guard original == nil, !isNow else { return }
            place = nil
            if station == foundName { station = "" }
        }
    }

    /// Vult alleen het formulier. Bewaren doe je zelf, na controle.
    private func apply(_ new: Receipt) {
        // Wat de vorige scan invulde en nu niet is gevonden, verdwijnt weer.
        if let value = new.liters { liters = Self.input(value) } else if receipt?.liters != nil { liters = "" }
        if let value = new.total { total = Self.input(value) } else if receipt?.total != nil { total = "" }
        if let value = new.date { date = min(value, Date()) }
        if let name = new.station, station.isEmpty || station == foundName || station == receipt?.station {
            station = name
            // Van de bon, dus niet meer weghalen bij een ander moment.
            foundName = nil
        }
        receipt = new
    }

    private var isNow: Bool { Date().timeIntervalSince(date) < 15 * 60 }

    private var odometerHint: String {
        if let stand = Dutch.whole(odometer), let earlier = controller.refuels.first(where: { $0.id != original?.id && $0.date < date && $0.odometer != nil })?.odometer,
           stand <= earlier || stand > earlier + 5000 {
            return "Klopt deze stand? Bij de vorige tankbeurt stond er \(Dutch.number(Double(earlier))) km."
        }
        if odometer.isEmpty, let estimate = controller.estimatedOdometer, original == nil {
            return "Naar schatting \(Dutch.number(Double(estimate))) km. Met de kilometerstand rekent de app je echte verbruik uit."
        }
        return "Met de kilometerstand rekent de app je echte verbruik uit, van volle tank tot volle tank."
    }

    private var isValid: Bool {
        (Dutch.decimal(liters) ?? 0) > 0 && (total.isEmpty || Dutch.decimal(total) != nil)
            && (odometer.isEmpty || Dutch.whole(odometer) != nil) && (range.isEmpty || Dutch.decimal(range) != nil)
    }

    private func save() {
        guard let amount = Dutch.decimal(liters) else { return }
        let refuel = Refuel(id: original?.id ?? UUID(), date: date, liters: amount, total: Dutch.decimal(total), odometer: Dutch.whole(odometer),
                            isFull: isFull, missedPrevious: missedPrevious, station: station.trimmingCharacters(in: .whitespaces), place: place)
        if controller.save(refuel, rangeKm: Dutch.decimal(range)) { dismiss() }
    }

    private static func input(_ value: Double) -> String { Dutch.number(value, decimals: 2).replacingOccurrences(of: ".", with: "") }

    private static func pricePerLiter(_ liters: String, _ total: String) -> Double? {
        guard let liters = Dutch.decimal(liters), liters > 0, let total = Dutch.decimal(total) else { return nil }
        return total / liters
    }
}

struct RefuelRow: View {
    let refuel: Refuel
    /// Verbruik sinds de vorige volle tank, als dat te berekenen is.
    var consumption: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(Dutch.day(refuel.date)).font(.headline)
                Spacer()
                if let total = refuel.total { Text(Dutch.euro(total)).font(.headline).monospacedDigit() }
            }
            if !refuel.station.isEmpty { Text(refuel.station).font(.subheadline) }
            Text(details).font(.subheadline).foregroundStyle(Color.muted)
        }
        .foregroundStyle(Color.primary)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        [Dutch.number(refuel.liters, decimals: 2) + " l", refuel.pricePerLiter.map { Dutch.euro($0, decimals: 3) + " per liter" },
         consumption.map { Dutch.number($0, decimals: 1) + " l/100 km" }].compactMap { $0 }.joined(separator: " · ")
    }
}

struct RefuelLog: View {
    @Environment(TripController.self) private var controller
    @State private var editing: Refuel?
    @State private var toDelete: Refuel?

    var body: some View {
        let usage = Dictionary(uniqueKeysWithValues: FuelLog.consumption(controller.refuels).map { ($0.id, $0.per100) })
        List {
            ForEach(controller.refuels) { refuel in
                Button { editing = refuel } label: { RefuelRow(refuel: refuel, consumption: usage[refuel.id]) }
                    .swipeActions { Button("Verwijder", systemImage: "trash") { toDelete = refuel }.tint(.red) }
            }
        }
        .overlay {
            if controller.refuels.isEmpty { ContentUnavailableView("Nog geen tankbeurten", systemImage: "fuelpump") }
        }
        .nightBackground()
        .navigationTitle("Tankbeurten")
        .toolbar {
            if !controller.refuels.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: CSVFile(name: "Tankbeurten Polo Pilot", text: TripExport.csv(controller.refuels)), preview: SharePreview("Tankbeurten Polo Pilot")) {
                        Label("Exporteer als CSV", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .sheet(item: $editing) { RefuelSheet($0) }
        .alert("Tankbeurt verwijderen?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { refuel in
            Button("Verwijder", role: .destructive) { controller.delete(refuel) }
            Button("Annuleer", role: .cancel) {}
        } message: { refuel in
            Text("De tankbeurt van \(Dutch.day(refuel.date)) telt dan niet meer mee in je verbruik.")
        }
    }
}
