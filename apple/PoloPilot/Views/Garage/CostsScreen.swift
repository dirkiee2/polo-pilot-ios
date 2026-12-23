import Charts
import PoloCore
import SwiftUI

struct CostsScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(GarageController.self) private var garage
    @State private var period = StatsPeriod.month
    @State private var offset = 0
    @State private var editing: Editing?
    @State private var toDelete: Expense?

    private struct Editing: Identifiable {
        var expense: Expense?
        var id: String { expense?.id.uuidString ?? "nieuw" }
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: "nl_NL")
        return calendar
    }

    var body: some View {
        let now = Date()
        let interval = period.interval(offset: offset, now: now, calendar: calendar) ?? DateInterval(start: now, duration: 0)
        let summary = summarize(interval, now)
        List {
            Section {
                Picker("Periode", selection: $period) {
                    Text("Maand").tag(StatsPeriod.month)
                    Text("Jaar").tag(StatsPeriod.year)
                }
                .pickerStyle(.segmented)
                stepper(interval)
            }
            totals(summary)
            chart(chartInterval(interval), now)
            expenses
        }
        .nightBackground()
        .navigationTitle("Kosten")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Voeg een uitgave toe", systemImage: "plus") { editing = Editing() } }
        }
        .sheet(item: $editing) { ExpenseEditor(expense: $0.expense) }
        .onChange(of: period) { offset = 0 }
        .alert("Uitgave verwijderen?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { expense in
            Button("Verwijder", role: .destructive) { garage.delete(expense) }
            Button("Annuleer", role: .cancel) {}
        } message: { expense in
            Text(expense.repeats == .none ? "Deze uitgave telt dan niet meer mee." : "Ook de eerdere keren tellen dan niet meer mee. Wil je alleen stoppen, vul dan een einddatum in.")
        }
    }

    private func summarize(_ interval: DateInterval, _ now: Date) -> CostSummary {
        CarCosts.summary(trips: controller.trips, refuels: controller.refuels, garage: garage.data, interval: interval, now: now, calendar: calendar,
                         fuelByCard: controller.car.paysFuelByCard)
    }

    /// Bij een maand laat de grafiek ook de vijf maanden ervoor zien.
    private func chartInterval(_ interval: DateInterval) -> DateInterval {
        guard period == .month, let start = calendar.date(byAdding: .month, value: -5, to: interval.start) else { return interval }
        return DateInterval(start: start, end: interval.end)
    }

    private func stepper(_ interval: DateInterval) -> some View {
        let style = Date.FormatStyle(locale: Locale(identifier: "nl_NL"), calendar: calendar)
        return HStack {
            Button("Vorige periode", systemImage: "chevron.left") { offset -= 1 }
            Spacer()
            Text(interval.start.formatted(period == .month ? style.month(.wide).year() : style.year())).font(.headline)
            Spacer()
            Button("Volgende periode", systemImage: "chevron.right") { offset += 1 }.disabled(offset == 0)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
    }

    private func totals(_ summary: CostSummary) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(Dutch.euro(summary.total)).font(.largeTitle.bold()).monospacedDigit()
                Text(summary.perKm.map { "\(Dutch.euro($0)) per km over \(Dutch.number(summary.km)) km" }
                     ?? "Per kilometer onbekend: minder dan 100 km gereden")
                    .font(.subheadline)
            }
            .accessibilityElement(children: .combine)
            ForEach(CostCategory.allCases, id: \.self) { category in
                if let amount = summary.byCategory[category] { LabeledContent(category.label, value: Dutch.euro(amount)) }
            }
        } footer: {
            Text("Alleen wat je hebt ingevuld, zonder afschrijving."
                 + (controller.car.paysFuelByCard ? " Brandstof via de tankpas telt niet mee." : "")
                 + (summary.fuelIsIncomplete ? " Niet van elke tankbeurt is het bedrag bekend." : ""))
        }
    }

    @ViewBuilder private func chart(_ interval: DateInterval, _ now: Date) -> some View {
        let bars = summarize(interval, now).bars
        if !bars.isEmpty {
            Section("Per maand") {
                Chart(bars) { bar in
                    BarMark(x: .value("Maand", bar.month, unit: .month, calendar: calendar), y: .value("Euro", bar.amount))
                        .foregroundStyle(by: .value("Soort", bar.category.label))
                        .cornerRadius(3)
                }
                .chartForegroundStyleScale(domain: CostCategory.allCases.map(\.label), range: CostCategory.allCases.map(\.color))
                .chartLegend(position: .bottom, alignment: .leading)
                .chartXScale(domain: interval.start...interval.end)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                    }
                }
                .frame(height: 220)
            }
        }
    }

    private var expenses: some View {
        Section("Uitgaven") {
            if garage.data.expenses.isEmpty {
                Text("Voeg vaste lasten, tol of een vignet toe met de plusknop. "
                     + (controller.car.paysFuelByCard ? "Onderhoud telt vanzelf mee." : "Tankbeurten en onderhoud tellen vanzelf mee."))
                    .foregroundStyle(Color.muted)
            }
            ForEach(garage.data.expenses) { expense in
                Button { editing = Editing(expense: expense) } label: { ExpenseRow(expense: expense) }
                    .swipeActions { Button("Verwijder", systemImage: "trash") { toDelete = expense }.tint(.red) }
            }
        }
    }
}

private extension CostCategory {
    // Uit elkaar te houden op donker en op wit; de bedragen staan er ook als tekst.
    var color: Color {
        switch self {
        case .fuel: Color(red: 0.224, green: 0.529, blue: 0.898)
        case .maintenance: Color(red: 0.851, green: 0.349, blue: 0.149)
        case .fixed: Color(red: 0.098, green: 0.620, blue: 0.439)
        case .road: Color(red: 0.788, green: 0.522, blue: 0.0)
        case .parking: Color(red: 0.835, green: 0.318, blue: 0.506)
        case .other: Color(red: 0.565, green: 0.522, blue: 0.914)
        }
    }
}

private struct ExpenseRow: View {
    let expense: Expense

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(expense.name.isEmpty ? expense.kind.label : expense.name).font(.headline)
                Spacer()
                Text(Dutch.euro(expense.amount)).font(.headline).monospacedDigit()
            }
            Text(details).font(.subheadline).foregroundStyle(Color.muted)
        }
        .foregroundStyle(Color.primary)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts = [expense.kind.label, expense.repeats.label]
        parts.append(expense.repeats == .none ? Dutch.day(expense.date) : "sinds \(Dutch.day(expense.date))")
        if expense.repeats != .none, let end = expense.endDate { parts.append("tot \(Dutch.day(end))") }
        return parts.joined(separator: " · ")
    }
}

private struct ExpenseEditor: View {
    @Environment(GarageController.self) private var garage
    @Environment(\.dismiss) private var dismiss
    private let original: Expense?
    @State private var name: String
    @State private var kind: Expense.Kind
    @State private var amount: String
    @State private var date: Date
    @State private var repeats: Expense.Repeats
    @State private var endDate: Date?

    init(expense: Expense?) {
        original = expense
        _name = State(initialValue: expense?.name ?? "")
        _kind = State(initialValue: expense?.kind ?? .other)
        _amount = State(initialValue: expense.map { GarageInput.text($0.amount) } ?? "")
        _date = State(initialValue: expense?.date ?? Date())
        _repeats = State(initialValue: expense?.repeats ?? .none)
        _endDate = State(initialValue: expense?.endDate)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Soort", selection: $kind) { ForEach(Expense.Kind.allCases, id: \.self) { Text($0.label) } }
                    TextRow(title: "Omschrijving", text: $name)
                    NumberField(title: "Bedrag", text: $amount, unit: "€")
                    Picker("Herhaalt", selection: $repeats) { ForEach(Expense.Repeats.allCases, id: \.self) { Text($0.label) } }
                    DatePicker(repeats == .none ? "Datum" : "Eerste keer", selection: $date, displayedComponents: .date)
                }
                if repeats != .none {
                    Section {
                        Toggle("Is gestopt", isOn: Binding(get: { endDate != nil }, set: { endDate = $0 ? endDate ?? Date() : nil }))
                        if let value = endDate {
                            DatePicker("Laatste maand", selection: Binding(get: { value }, set: { endDate = $0 }), displayedComponents: .date)
                        }
                    } footer: {
                        Text("Een terugkerend bedrag telt per maand voor zijn deel mee.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(original == nil ? "Uitgave" : "Wijzig uitgave")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Bewaar", action: save).disabled((Dutch.decimal(amount) ?? 0) <= 0) }
            }
        }
    }

    private func save() {
        guard let value = Dutch.decimal(amount) else { return }
        let expense = Expense(id: original?.id ?? UUID(), name: name.trimmingCharacters(in: .whitespaces), kind: kind, amount: value,
                              date: date, repeats: repeats, endDate: repeats == .none ? nil : endDate)
        if garage.save(expense) { dismiss() }
    }
}
