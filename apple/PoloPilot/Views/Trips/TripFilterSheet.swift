import PoloCore
import SwiftUI

/// Kiezen op soort, periode en reis. Het zoekveld staat boven de lijst zelf.
struct TripFilterSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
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
                    Picker("Periode", selection: $filter.period) {
                        ForEach(TripFilter.Period.allCases, id: \.self) { Text($0.label) }
                    }
                    if filter.period == .custom {
                        DatePicker("Van", selection: $filter.from, displayedComponents: .date)
                        DatePicker("Tot en met", selection: $filter.to, displayedComponents: .date)
                    }
                    if !controller.journeys.isEmpty {
                        Picker("Reis", selection: $filter.journeyID) {
                            Text("Alle ritten").tag(UUID?.none)
                            ForEach(controller.journeys) { Text($0.name).tag(Optional($0.id)) }
                        }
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
}
