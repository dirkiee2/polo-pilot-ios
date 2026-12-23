import PoloCore
import SwiftUI

struct LogScreen: View {
    @Environment(TripController.self) private var controller
    @State private var tripToDelete: Trip?

    var body: some View {
        NavigationStack {
            List {
                if !controller.trips.isEmpty {
                    Section {
                        LabeledContent("Zakelijk", value: total(.business))
                        LabeledContent("Privé", value: total(.personal))
                    } header: {
                        Text("Dit jaar")
                    }
                }
                Section {
                    ForEach(controller.trips) { trip in
                        NavigationLink(value: trip.id) { TripRow(trip: trip) }
                            .swipeActions {
                                Button("Verwijder", systemImage: "trash") { tripToDelete = trip }.tint(.red)
                            }
                    }
                }
            }
            .overlay {
                if controller.trips.isEmpty {
                    ContentUnavailableView("Nog geen ritten", systemImage: "road.lanes", description: Text("Een afgeronde rit staat hier vanzelf."))
                }
            }
            .navigationTitle("Ritten")
            .navigationDestination(for: UUID.self) { id in
                if let trip = controller.trips.first(where: { $0.id == id }) { TripDetail(trip: trip) }
            }
            .toolbar {
                if !controller.trips.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: CSVFile(trips: controller.trips), preview: SharePreview("Ritten Polo Pilot")) {
                            Label("Exporteer als CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .alert("Rit verwijderen?", isPresented: Binding(get: { tripToDelete != nil }, set: { if !$0 { tripToDelete = nil } }), presenting: tripToDelete) { trip in
                Button("Verwijder", role: .destructive) { controller.delete(trip) }
                Button("Annuleer", role: .cancel) {}
            } message: { trip in
                Text("De rit van \(Dutch.day(trip.startedAt)) verdwijnt uit je registratie.")
            }
        }
    }

    private func total(_ purpose: TripPurpose) -> String {
        let calendar = Calendar.current, year = calendar.component(.year, from: Date())
        let km = controller.trips.filter { $0.purpose == purpose && calendar.component(.year, from: $0.startedAt) == year }
            .reduce(0) { $0 + $1.distanceKm }
        return "\(Dutch.number(km)) km"
    }
}

struct CSVFile: Transferable {
    let trips: [Trip]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data(TripExport.csv($0.trips).utf8) }
            .suggestedFileName("Ritten Polo Pilot.csv")
    }
}

private struct TripRow: View {
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Dutch.day(trip.startedAt)).font(.headline)
                Spacer()
                Text("\(Dutch.number(trip.distanceKm)) km").font(.headline).monospacedDigit()
            }
            Text("\(trip.start?.address ?? "Onbekend vertrek") → \(trip.end?.address ?? "onbekende aankomst")")
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            Text(trip.purpose.label).font(.caption.weight(.semibold)).foregroundStyle(trip.purpose == .business ? Color.pilot : .secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TripDetail: View {
    @Environment(TripController.self) private var controller
    let trip: Trip
    @State private var startOdometer: String
    @State private var endOdometer: String
    @State private var consumption: String
    @State private var price: String

    init(trip: Trip) {
        self.trip = trip
        _startOdometer = State(initialValue: trip.startOdometer.map(String.init) ?? "")
        _endOdometer = State(initialValue: trip.endOdometer.map(String.init) ?? "")
        _consumption = State(initialValue: trip.consumption.map { Dutch.number($0, decimals: 1) } ?? "")
        _price = State(initialValue: trip.pricePerLiter.map { Dutch.number($0, decimals: 3) } ?? "")
    }

    var body: some View {
        Form {
            Section {
                Picker("Soort rit", selection: bind(\.purpose)) {
                    ForEach(TripPurpose.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Afstand", value: "\(Dutch.number(trip.distanceKm, decimals: 1)) km")
                LabeledContent("Volgens", value: trip.odometerKm != nil ? "Kilometerteller" : trip.hasGap ? "GPS, deels geschat" : "GPS")
                LabeledContent("Vertrek", value: Dutch.clock(trip.startedAt))
                if let end = trip.endedAt {
                    LabeledContent("Aankomst", value: Dutch.clock(end))
                    LabeledContent("Rijtijd", value: Dutch.duration(trip.drivingSeconds(at: end)))
                    LabeledContent("Pauze", value: Dutch.duration(trip.breakSeconds))
                }
            }
            Section("Adressen") {
                TextField("Vertrekadres", text: address(\.start), axis: .vertical)
                TextField("Aankomstadres", text: address(\.end), axis: .vertical)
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
            Section("Notitie") { TextField("Bijvoorbeeld het doel van de rit", text: bind(\.note), axis: .vertical) }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Dutch.day(trip.startedAt))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: startOdometer) { _, new in if new.isEmpty || Dutch.whole(new) != nil { edit { $0.startOdometer = Dutch.whole(new) } } }
        .onChange(of: endOdometer) { _, new in if new.isEmpty || Dutch.whole(new) != nil { edit { $0.endOdometer = Dutch.whole(new) } } }
        .onChange(of: consumption) { _, new in if new.isEmpty || Dutch.decimal(new) != nil { edit { $0.consumption = Dutch.decimal(new) } } }
        .onChange(of: price) { _, new in if new.isEmpty || Dutch.decimal(new) != nil { edit { $0.pricePerLiter = Dutch.decimal(new) } } }
    }

    private func edit(_ change: (inout Trip) -> Void) { controller.edit(trip.id, change) }

    private func bind<Value: Sendable>(_ path: WritableKeyPath<Trip, Value> & Sendable) -> Binding<Value> {
        Binding(get: { trip[keyPath: path] }, set: { new in edit { $0[keyPath: path] = new } })
    }

    private func address(_ path: WritableKeyPath<Trip, Place?> & Sendable) -> Binding<String> {
        Binding(get: { trip[keyPath: path]?.address ?? "" }, set: { new in
            edit {
                var place = $0[keyPath: path] ?? Place(latitude: 0, longitude: 0)
                place.address = new
                $0[keyPath: path] = place
            }
        })
    }
}
