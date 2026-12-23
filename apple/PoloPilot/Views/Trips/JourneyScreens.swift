import PoloCore
import SwiftUI

/// Alle reizen, de nieuwste eerst.
struct JourneyListScreen: View {
    @Environment(TripController.self) private var controller
    @State private var new: Journey?

    var body: some View {
        List(sorted, id: \.journey.id) { item in
            NavigationLink(value: LogRoute.journey(item.journey.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.journey.name).font(.headline)
                    Text(subtitle(item.journey, item.period)).font(.subheadline).foregroundStyle(Color.muted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .overlay {
            if controller.journeys.isEmpty {
                ContentUnavailableView("Nog geen reizen", systemImage: "suitcase",
                                       description: Text("Bundel de ritten van een vakantie of klus, met kosten en hoogteprofiel."))
            }
        }
        .nightBackground()
        .navigationTitle("Reizen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Maak een reis", systemImage: "plus") { new = Journey(name: "") }
                    .disabled(controller.trips.isEmpty)
            }
        }
        .sheet(item: $new) { JourneyEditor(journey: $0) }
    }

    private var sorted: [(journey: Journey, period: DateInterval?)] {
        controller.journeys.map { (journey: $0, period: $0.period(trips: controller.trips, calendar: .current)) }
            .sorted { ($0.period?.start ?? .distantPast) > ($1.period?.start ?? .distantPast) }
    }

    private func subtitle(_ journey: Journey, _ period: DateInterval?) -> String {
        let trips = journey.trips(in: controller.trips)
        guard let period else { return "Geen ritten" }
        let km = trips.reduce(0) { $0 + $1.distanceKm }
        let count = trips.count == 1 ? "1 rit" : "\(trips.count) ritten"
        let first = Dutch.day(period.start), last = Dutch.day(period.end.addingTimeInterval(-1))
        return "\(first == last ? first : "\(first) tot \(last)") · \(count) · \(Dutch.number(km)) km"
    }
}

/// Een reis maken of wijzigen.
struct JourneyEditor: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @State private var journey: Journey

    init(journey: Journey) {
        _journey = State(initialValue: journey)
    }

    var body: some View {
        let period = journey.period(trips: controller.trips, calendar: .current)
        NavigationStack {
            Form {
                Section("Naam") {
                    TextField("Bijvoorbeeld Wintersport", text: $journey.name)
                }
                Section {
                    NavigationLink {
                        JourneyTripPicker(selection: $journey.tripIDs)
                    } label: {
                        LabeledContent("Kies ritten", value: "\(journey.trips(in: controller.trips).count)")
                    }
                }
                refuelSection(period)
                expenseSection(period)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(controller.journeys.contains { $0.id == journey.id } ? "Reis wijzigen" : "Nieuwe reis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar", action: save).disabled(name.isEmpty || journey.trips(in: controller.trips).isEmpty)
                }
            }
        }
    }

    private var name: String { journey.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder
    private func refuelSection(_ period: DateInterval?) -> some View {
        let refuels = controller.refuels.filter { journey.offers($0.id, date: $0.date, period: period, calendar: .current) }
        if !refuels.isEmpty {
            Section("Tankbeurten") {
                ForEach(refuels) { refuel in
                    cost(refuel.id, refuel.date, period,
                         title: refuel.station.isEmpty ? "Tankbeurt" : refuel.station,
                         amount: refuel.total.map { Dutch.euro($0) } ?? "bedrag onbekend")
                }
            }
        }
    }

    @ViewBuilder
    private func expenseSection(_ period: DateInterval?) -> some View {
        let expenses = controller.garage.data.expenses.filter {
            $0.repeats == .none && Journey.expenseKinds.contains($0.kind)
                && journey.offers($0.id, date: $0.date, period: period, calendar: .current)
        }
        if !expenses.isEmpty {
            Section {
                ForEach(expenses) { expense in
                    cost(expense.id, expense.date, period,
                         title: expense.name.isEmpty ? expense.kind.label : expense.name, amount: Dutch.euro(expense.amount))
                }
            } header: {
                Text("Tol, vignet en parkeren")
            } footer: {
                Text("Uit de garage. Wat in de periode valt staat aan. Kosten van vlak ervoor kun je zelf aanzetten.")
            }
        }
    }

    private func cost(_ id: UUID, _ date: Date, _ period: DateInterval?, title: String, amount: String) -> some View {
        Toggle(isOn: Binding(get: { journey.includes(id, date: date, period: period) },
                             set: { journey.set(id, date: date, included: $0, period: period) })) {
            Text(title)
            Text("\(Dutch.day(date)) · \(amount)")
        }
    }

    private func save() {
        journey.name = name
        if controller.save(journey) { dismiss() }
    }
}

private struct JourneyTripPicker: View {
    @Environment(TripController.self) private var controller
    @Binding var selection: [UUID]

    var body: some View {
        List(controller.trips) { trip in
            let isOn = selection.contains(trip.id)
            Button {
                if isOn { selection.removeAll { $0 == trip.id } } else { selection.append(trip.id) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isOn ? Color.pilot : .muted)
                        .accessibilityHidden(true)
                    TripRow(trip: trip)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        .navigationTitle("Ritten")
        .navigationBarTitleDisplayMode(.inline)
    }
}
