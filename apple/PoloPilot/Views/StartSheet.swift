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
    @State private var suggestion = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(title: "Actieradius", text: $range, unit: "km")
                    NumberField(title: "Kilometerstand", text: $odometer, unit: "km", whole: true)
                } footer: {
                    Text(!suggestion.isEmpty && odometer == suggestion ? "Schatting. Controleer met je dashboard." : "Mag je leeg laten.")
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
            .onAppear {
                guard odometer.isEmpty, let estimate = controller.suggestedOdometer else { return }
                suggestion = String(estimate)
                odometer = suggestion
            }
        }
        .presentationDetents([.medium])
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
