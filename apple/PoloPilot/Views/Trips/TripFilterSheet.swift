import PoloCore
import SwiftUI

/// Kiezen op soort en periode. Het zoekveld staat boven de lijst zelf.
struct TripFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TripController.self) private var controller
    @Binding var filter: TripFilter

    var body: some View {
        NavigationStack {
            Form {
                Section("Soort rit") {
                    Picker("Soort rit", selection: $filter.purpose) {
                        Text("Alles").tag(TripPurpose?.none)
                        ForEach(TripPurpose.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Menu("Kies een maand") {
                        ForEach(months, id: \.start) { month in
                            Button(month.start.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).month(.wide).year())) {
                                filter.period = .custom
                                (filter.from, filter.to) = (month.start, month.end.addingTimeInterval(-1))
                            }
                        }
                    }
                    .disabled(controller.trips.isEmpty)
                    Picker("Periode", selection: $filter.period) {
                        ForEach(TripFilter.Period.allCases, id: \.self) { Text($0.label) }
                    }
                    if filter.period == .custom {
                        DatePicker("Van", selection: $filter.from, displayedComponents: .date)
                        DatePicker("Tot en met", selection: $filter.to, displayedComponents: .date)
                    }
                }
                Section {
                    Button("Wis filter") { filter = TripFilter() }.disabled(!filter.isActive)
                }
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// De maanden waarin je hebt gereden, nieuwste eerst.
    private var months: [DateInterval] {
        let all = controller.trips.compactMap { Calendar.current.dateInterval(of: .month, for: $0.startedAt) }
        return Dictionary(all.map { ($0.start, $0) }, uniquingKeysWith: { first, _ in first }).values.sorted { $0.start > $1.start }
    }
}
