import PoloCore
import SwiftUI

/// Kilometerstand en actieradius van nu overtikken van het dashboard.
struct DashboardSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @State private var odometer = ""
    @State private var range = ""
    @State private var confirmsLower = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(title: "Kilometerstand", text: $odometer, unit: "km", whole: true)
                    NumberField(title: "Actieradius", text: $range, unit: "km", whole: true)
                } header: {
                    Text("Van het dashboard")
                } footer: {
                    Text("Vul in wat je nu op het dashboard ziet. Een van beide mag leeg blijven.")
                }
                if let known = higherKnown {
                    Section {
                        Label("Dit is lager dan de bekende stand van \(Dutch.number(Double(known))) km. Controleer het getal.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.warning)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar") {
                        if higherKnown == nil { save() } else { confirmsLower = true }
                    }
                    .disabled(!isValid)
                }
            }
            .alert("Lagere stand bewaren?", isPresented: $confirmsLower) {
                Button("Bewaar toch", role: .destructive) { save() }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("Een kilometerteller loopt niet terug. Bewaar alleen als dit echt op je dashboard staat.")
            }
        }
        // Over dit venster heen kan het scherm eronder geen melding tonen.
        .modifier(ProblemAlert())
    }

    /// De laatst bekende echte stand, als die hoger is dan wat je nu typt.
    private var higherKnown: Int? {
        let trips = controller.trips + (controller.active.map { [$0.trip] } ?? [])
        guard let typed = Dutch.whole(odometer),
              let known = CarEstimate.lastReading(trips: trips, refuels: controller.refuels, car: controller.car)?.km,
              typed < known else { return nil }
        return known
    }

    private var isValid: Bool {
        !(odometer.isEmpty && range.isEmpty) && (odometer.isEmpty || Dutch.whole(odometer) != nil)
            && (range.isEmpty || Dutch.whole(range) != nil)
    }

    private func save() {
        if controller.saveDashboard(odometer: Dutch.whole(odometer), rangeKm: Dutch.whole(range)) { dismiss() }
    }
}
