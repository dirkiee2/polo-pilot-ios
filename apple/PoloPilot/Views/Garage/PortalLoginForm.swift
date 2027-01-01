import SwiftUI

/// Je e-mailadres en wachtwoord van Volkswagen, zodat de app zelf weer kan inloggen.
struct PortalLoginForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TripController.self) private var controller
    @Environment(PortalConnection.self) private var portal
    let openWebsite: () -> Void
    let done: () -> Void
    @State private var email = ""
    @State private var password = ""
    @State private var problem: String?
    @State private var attempt: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("E-mailadres", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Wachtwoord", text: $password)
                        .textContentType(.password)
                    if let problem { Text(problem).font(.subheadline).foregroundStyle(Color.warning) }
                } footer: {
                    Text("Je wachtwoord staat versleuteld in de sleutelhanger van deze iPhone. De app stuurt het alleen naar de inlogpagina van Volkswagen. Het staat niet in een back-up van de app of in het logboek.")
                }
                Section {
                    Button("Log in op de website", systemImage: "safari", action: openWebsite)
                } footer: {
                    Text("Zonder je wachtwoord te bewaren. Na ongeveer een uur moet je dan opnieuw inloggen.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaBar(edge: .bottom) { saveButton }
            .navigationTitle("Inloggen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Sluit", systemImage: "xmark") { dismiss() } }
            }
        }
        // Sluiten breekt een poging af, en het wachtwoord blijft niet hangen.
        .onDisappear {
            attempt?.cancel()
            password = ""
        }
    }

    private var saveButton: some View {
        Button(action: save) {
            HStack {
                if attempt != nil { ProgressView() }
                Text("Bewaar en log in").font(.headline).foregroundStyle(Color.night)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .disabled(email.isEmpty || password.isEmpty || attempt != nil || portal.isBusy)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func save() {
        problem = nil
        attempt = Task {
            let answer = await portal.logIn(email: email.trimmingCharacters(in: .whitespaces), password: password, into: controller)
            guard !Task.isCancelled else { return }
            attempt = nil
            if let answer {
                problem = answer
            } else {
                done()
                dismiss()
            }
        }
    }
}
