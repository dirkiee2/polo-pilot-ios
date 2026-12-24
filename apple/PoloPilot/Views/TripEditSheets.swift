import PoloCore
import SwiftUI

/// Een rit achteraf invoeren, leeg of vanuit een voorstel van de sluitcontrole.
struct AddTripSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @State private var departure: Date
    @State private var arrival: Date
    @State private var purpose: TripPurpose
    @State private var startOdometer: String
    @State private var endOdometer: String
    @State private var distance = ""
    @State private var startAddress = ""
    @State private var endAddress = ""
    @State private var note: String

    init(_ proposal: Trip? = nil) {
        let departure = proposal?.startedAt ?? Date().addingTimeInterval(-3600)
        _departure = State(initialValue: departure)
        _arrival = State(initialValue: proposal?.endedAt ?? departure.addingTimeInterval(3600))
        _purpose = State(initialValue: proposal?.purpose ?? .personal)
        _startOdometer = State(initialValue: proposal?.startOdometer.map(String.init) ?? "")
        _endOdometer = State(initialValue: proposal?.endOdometer.map(String.init) ?? "")
        _note = State(initialValue: proposal?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                timeSection
                odometerSection
                Section("Adressen, mag je leeg laten") {
                    TextField("Vertrekadres", text: $startAddress, axis: .vertical)
                    TextField("Aankomstadres", text: $endAddress, axis: .vertical)
                }
                Section("Notitie") {
                    TextField("Bijvoorbeeld het doel van de rit", text: $note, axis: .vertical)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Rit toevoegen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Bewaar", action: save).disabled(trip == nil) }
            }
        }
    }

    private var timeSection: some View {
        Section {
            DatePicker("Vertrek", selection: $departure, in: ...Date())
            DatePicker("Aankomst", selection: $arrival, in: ...Date())
            Picker("Soort rit", selection: $purpose) {
                ForEach(TripPurpose.allCases, id: \.self) { Text($0.label) }
            }
            .pickerStyle(.segmented)
        } footer: {
            if arrival <= departure {
                Text("De aankomst moet na het vertrek liggen.").foregroundStyle(Color.warning)
            } else if overlaps {
                Text("Let op: in deze tijd staat al een andere rit. Je kunt wel bewaren.").foregroundStyle(Color.warning)
            }
        }
    }

    private var odometerSection: some View {
        Section {
            NumberField(title: "Beginstand", text: $startOdometer, unit: "km", whole: true)
            NumberField(title: "Eindstand", text: $endOdometer, unit: "km", whole: true)
            if !hasBothReadings { NumberField(title: "Afstand", text: $distance, unit: "km") }
        } header: {
            Text("Kilometers")
        } footer: {
            Text(odometerHint)
        }
    }

    private var hasBothReadings: Bool { Dutch.whole(startOdometer) != nil && Dutch.whole(endOdometer) != nil }

    private var odometerHint: String {
        if let start = Dutch.whole(startOdometer), let end = Dutch.whole(endOdometer) {
            return end < start ? "De eindstand is lager dan de beginstand." : "De afstand is \(Dutch.number(Double(end - start))) km."
        }
        return "Vul beide standen in, of anders de afstand."
    }

    private var overlaps: Bool {
        let all = controller.trips + (controller.active.map { [$0.trip] } ?? [])
        return all.contains { $0.startedAt < arrival && ($0.endedAt ?? .distantFuture) > departure }
    }

    /// `nil` zolang de invoer niet klopt.
    private var trip: Trip? {
        let start = Dutch.whole(startOdometer), end = Dutch.whole(endOdometer)
        guard arrival > departure, startOdometer.isEmpty || start != nil, endOdometer.isEmpty || end != nil else { return nil }
        var trip = Trip(purpose: purpose, startedAt: departure, startOdometer: start)
        trip.endedAt = arrival
        trip.endOdometer = end
        if let start, let end {
            guard end >= start else { return nil }
        } else {
            guard let km = Dutch.decimal(distance), km > 0 else { return nil }
            trip.gpsMeters = km * 1000
        }
        trip.start = Self.place(startAddress)
        trip.end = Self.place(endAddress)
        trip.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.isManual = true
        return trip
    }

    /// Alleen een adres, zonder plek op de kaart.
    private static func place(_ text: String) -> Place? {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty ? nil : Place(latitude: 0, longitude: 0, address: address)
    }

    private func save() {
        guard let trip, controller.add(trip) else { return }
        dismiss()
    }
}

/// Vertrek en aankomst van een afgeronde rit verbeteren.
struct TripTimesSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    let trip: Trip
    @State private var departure: Date
    @State private var arrival: Date

    init(trip: Trip) {
        self.trip = trip
        _departure = State(initialValue: trip.startedAt)
        _arrival = State(initialValue: trip.endedAt ?? trip.startedAt)
    }

    var body: some View {
        let problem = TripEditing.timeProblem(start: departure, end: arrival, now: Date())
        NavigationStack {
            Form {
                Section {
                    DatePicker("Vertrek", selection: $departure, in: ...Date())
                    DatePicker("Aankomst", selection: $arrival, in: ...Date())
                } footer: {
                    footer(problem)
                }
            }
            .navigationTitle("Tijden aanpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Bewaar", action: save).disabled(problem != nil) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func footer(_ problem: TripEditing.TimeProblem?) -> some View {
        switch problem {
        case .arrivalNotAfterDeparture?: Text("De aankomst moet na het vertrek liggen.").foregroundStyle(Color.warning)
        case .inFuture?: Text("De aankomst kan niet in de toekomst liggen.").foregroundStyle(Color.warning)
        case nil:
            if let other = overlapping {
                Text("Let op: in deze tijd valt ook de rit van \(Dutch.day(other.startedAt)), \(Dutch.clock(other.startedAt)). Je kunt wel bewaren.")
                    .foregroundStyle(Color.warning)
            } else {
                Text("Kilometers en standen blijven gelijk. Pauzes buiten de rit vervallen.")
            }
        }
    }

    private var overlapping: Trip? {
        let all = controller.trips + (controller.active.map { [$0.trip] } ?? [])
        return TripEditing.overlapping(trip.id, start: departure, end: arrival, in: all).first
    }

    private func save() {
        // Zonder wijziging valt er niets te bewaren.
        if departure == trip.startedAt, arrival == trip.endedAt { return dismiss() }
        if controller.setTimes(trip.id, start: departure, end: arrival) { dismiss() }
    }
}

/// Het menu in het ritdetail: samenvoegen met de vorige rit, splitsen of verwijderen.
struct TripEditMenu: ViewModifier {
    @Environment(TripController.self) private var controller
    let trip: Trip
    /// Bewaart eerst wat er nog in een veld staat.
    var prepare: @MainActor () -> Void = {}
    @State private var showsSplit = false
    @State private var mergeWith: Trip?
    @State private var confirmsDelete = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                if trip.endedAt != nil {
                    ToolbarItem(placement: .topBarTrailing) { menu }
                }
            }
            .sheet(isPresented: $showsSplit) { SplitTripSheet(trip: trip) }
            .alert("Ritten samenvoegen?", isPresented: Binding(get: { mergeWith != nil }, set: { if !$0 { mergeWith = nil } }), presenting: mergeWith) { previous in
                if previous.purpose == trip.purpose {
                    Button("Voeg samen") { Task { await controller.merge(previous, trip) } }
                } else {
                    ForEach(TripPurpose.allCases, id: \.self) { purpose in
                        Button(purpose.label) { Task { await controller.merge(previous, trip, purpose: purpose) } }
                    }
                }
                Button("Annuleer", role: .cancel) {}
            } message: { previous in
                Text(message(previous))
            }
            .alert("Rit verwijderen?", isPresented: $confirmsDelete) {
                Button("Verwijder", role: .destructive) { controller.delete(trip) }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("Je kunt hem 30 dagen terughalen.")
            }
            #if DEBUG
            .task {
                guard Demo.screen == "splitsen" else { return }
                // Eerst het scherm laten inschuiven, anders verschijnt het venster soms niet.
                try? await Task.sleep(for: .seconds(1))
                showsSplit = true
            }
            #endif
    }

    private var menu: some View {
        Menu("Rit aanpassen", systemImage: "ellipsis") {
            if let previous {
                Button("Voeg samen met vorige rit", systemImage: "arrow.triangle.merge") {
                    prepare()
                    mergeWith = previous
                }
            }
            Button("Splits deze rit", systemImage: "scissors") {
                prepare()
                showsSplit = true
            }
            Button("Verwijder rit", systemImage: "trash", role: .destructive) {
                prepare()
                confirmsDelete = true
            }
        }
    }

    /// De rit hiervoor, als die hooguit een dag eerder eindigde en samenvoegen kan.
    private var previous: Trip? {
        guard let earlier = controller.trips.filter({ $0.startedAt < trip.startedAt }).max(by: { $0.startedAt < $1.startedAt }),
              TripEditing.canMerge(earlier, trip), let end = earlier.endedAt,
              trip.startedAt.timeIntervalSince(end) <= 24 * 3600 else { return nil }
        return earlier
    }

    private func message(_ previous: Trip) -> String {
        func times(_ trip: Trip) -> String {
            "\(Dutch.day(trip.startedAt)), \(Dutch.clock(trip.startedAt)) tot \(Dutch.clock(trip.endedAt ?? trip.startedAt))"
        }
        let km = TripEditing.merge(previous, trip).map { Dutch.number($0.distanceKm, decimals: 1) } ?? "onbekend"
        let text = "\(times(previous)) en \(times(trip)) worden één rit van \(km) km."
        guard previous.purpose != trip.purpose else { return text }
        return text + " De ene rit is privé, de andere zakelijk. Alle kilometers krijgen de soort die je kiest."
    }
}

/// Kiezen waar een rit geknipt wordt, met beide delen vooraf in beeld.
struct SplitTripSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    let trip: Trip
    @State private var time: Date
    @State private var route: Route?
    @State private var isSaving = false

    init(trip: Trip) {
        self.trip = trip
        let end = trip.endedAt ?? trip.startedAt
        let pause = TripEditing.suggestedSplits(trip).first
        _time = State(initialValue: pause.map { Self.middle($0) } ?? trip.startedAt.addingTimeInterval(end.timeIntervalSince(trip.startedAt) / 2))
    }

    var body: some View {
        let parts = route.flatMap { TripEditing.split(trip, at: time, route: $0) }
        NavigationStack {
            Form {
                if hasOnlyOdometer {
                    Section { Text("Deze rit heeft alleen kilometerstanden. Splitsen kan dan niet.") }
                } else {
                    suggestions
                    Section("Zelf kiezen") {
                        DatePicker("Knippen op", selection: $time, in: trip.startedAt...max(trip.startedAt, trip.endedAt ?? trip.startedAt))
                    }
                    preview(parts)
                }
            }
            .navigationTitle("Rit splitsen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Splits", action: split).disabled(parts == nil || isSaving) }
            }
        }
        .task { route = await controller.route(of: trip.id) }
    }

    private var hasOnlyOdometer: Bool { trip.gpsMeters == 0 && (trip.odometerKm ?? 0) > 0 }

    @ViewBuilder
    private var suggestions: some View {
        let pauses = TripEditing.suggestedSplits(trip)
        if !pauses.isEmpty {
            Section("Lange pauzes") {
                ForEach(Array(pauses.enumerated()), id: \.offset) { _, pause in
                    Button("\(Dutch.clock(pause.start)), pauze van \(Dutch.duration(pause.seconds))") { time = Self.middle(pause) }
                }
            }
        }
    }

    @ViewBuilder
    private func preview(_ parts: (first: Trip, second: Trip)?) -> some View {
        if let parts {
            Section {
                row("Eerste rit", parts.first)
                row("Tweede rit", parts.second)
            } header: {
                Text("Resultaat")
            } footer: {
                Text(trip.odometerKm == nil
                     ? "De kilometerstand op het knippunt is onbekend. Je kunt die daarna zelf invullen."
                     : "De kilometers van de teller zijn naar de route verdeeld en dus per deel geschat. De stand op het knippunt is onbekend. Je kunt die daarna zelf invullen.")
            }
        } else if route != nil {
            Section { Text("Kies een tijd met aan beide kanten minstens een minuut rijden.") }
        }
    }

    private func row(_ title: String, _ part: Trip) -> some View {
        LabeledContent(title) {
            VStack(alignment: .trailing) {
                Text("\(Dutch.clock(part.startedAt)) tot \(Dutch.clock(part.endedAt ?? part.startedAt))")
                Text("\(Dutch.number(part.distanceKm, decimals: 1)) km")
            }
            .monospacedDigit()
        }
    }

    private static func middle(_ pause: Break) -> Date { pause.start.addingTimeInterval(pause.seconds / 2) }

    private func split() {
        isSaving = true
        Task {
            if await controller.split(trip, at: time) { dismiss() }
            isSaving = false
        }
    }
}
