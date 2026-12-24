import PoloCore
import SwiftUI

/// Kort venster op het beginscherm: controleren en met één tik vertrekken.
struct StartSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    /// Na het starten opent het beginscherm de rit, zodra dit venster dicht is.
    let started: () -> Void
    @State private var purpose = TripPurpose.personal
    @State private var range = ""
    @State private var odometer = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(title: "Actieradius", text: $range, unit: "km")
                    NumberField(title: "Kilometerstand", text: $odometer, unit: "km", whole: true)
                } footer: {
                    Text(hint)
                }
                Section {
                    Picker("Soort rit", selection: $purpose) {
                        ForEach(TripPurpose.allCases, id: \.self) { Text($0.label) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaBar(edge: .bottom) { startButton }
            .navigationTitle("Nieuwe rit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }

    /// De schatting staat alleen als hulp onder de velden. Bewaard wordt alleen wat je typt.
    private var hint: String {
        guard odometer.isEmpty, let estimate = controller.suggestedOdometer else { return "Mag je leeg laten." }
        return "Schatting: \(Dutch.number(Double(estimate))) km. Kijk op je dashboard. Mag je leeg laten."
    }

    private var input: TripStart? { TripStart(purpose: purpose, odometer: odometer, range: range) }

    private var startButton: some View {
        Button {
            guard let input else { return }
            controller.start(input)
            started()
            dismiss()
        } label: {
            Label("Start rit", systemImage: "play.fill")
                .font(.headline)
                .foregroundStyle(Color.night)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .disabled(input == nil)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}
