import LocalAuthentication
import PoloCore
import QuickLook
import SwiftUI

struct GloveboxScreen: View {
    @Environment(GarageController.self) private var garage
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    #if DEBUG
    @State private var isUnlocked = Demo.screen == "handschoenenkastje"
    #else
    @State private var isUnlocked = false
    #endif
    @State private var isEditing = false
    @State private var preview: URL?
    @State private var toDelete: Glovebox.Document?
    @State private var documentName = ""
    @State private var lockMessage: String?

    var body: some View {
        let box = garage.data.glovebox
        List {
            pressures(box)
            assistance(box)
            specs(box)
            papers(box)
        }
        .nightBackground()
        .navigationTitle("Handschoenenkastje")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Wijzig") { isEditing = true } }
        }
        .sheet(isPresented: $isEditing) { GloveboxEditor(box: box, showsPolicy: isUnlocked) }
        .quickLookPreview($preview)
        .alert("Document verwijderen?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { document in
            Button("Verwijder", role: .destructive) { garage.delete(document) }
            Button("Annuleer", role: .cancel) {}
        } message: { document in
            Text("\(document.name) verdwijnt van deze iPhone.")
        }
        .onChange(of: phase) { _, new in
            guard new == .background else { return }
            isUnlocked = false
            preview = nil
            isEditing = false
        }
    }

    private func pressures(_ box: Glovebox) -> some View {
        Section {
            Grid(horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("")
                    Text("Voor").font(.subheadline)
                    Text("Achter").font(.subheadline)
                }
                pressureRow("Normaal", box.frontNormal, box.rearNormal)
                pressureRow("Beladen", box.frontLoaded, box.rearLoaded)
            }
            .frame(maxWidth: .infinity)
        } header: {
            Text("Bandenspanning in bar")
        } footer: {
            Text("Neem de waarden over van de sticker in de auto of uit het instructieboekje. Meet bij koude banden.")
        }
    }

    private func pressureRow(_ title: String, _ front: Double?, _ rear: Double?) -> some View {
        GridRow {
            Text(title).font(.headline).gridColumnAlignment(.leading)
            ForEach(Array([front, rear].enumerated()), id: \.offset) { index, value in
                Text(value.map { Dutch.number($0, decimals: 1) } ?? "–")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                    .accessibilityLabel("\(title) \(index == 0 ? "voor" : "achter"): \(value.map { "\(Dutch.number($0, decimals: 1)) bar" } ?? "onbekend")")
            }
        }
    }

    @ViewBuilder private func assistance(_ box: Glovebox) -> some View {
        Section("Pechhulp") {
            if box.assistancePhone.isEmpty {
                Text("Nog geen telefoonnummer ingevuld.").foregroundStyle(Color.muted)
            } else {
                Button { call(box.assistancePhone) } label: {
                    Label("Bel \(box.assistanceName.isEmpty ? "pechhulp" : box.assistanceName)", systemImage: "phone.fill").font(.title3.bold())
                }
                LabeledContent("Nummer", value: box.assistancePhone)
            }
        }
    }

    private func specs(_ box: Glovebox) -> some View {
        Section("Auto") {
            LabeledContent("Olie", value: box.oil.isEmpty ? "Onbekend" : box.oil)
            LabeledContent("Bandenmaat", value: box.tireSize.isEmpty ? "Onbekend" : box.tireSize)
        }
    }

    private func papers(_ box: Glovebox) -> some View {
        Section {
            if isUnlocked {
                LabeledContent("Verzekeraar", value: box.insurer.isEmpty ? "Onbekend" : box.insurer)
                LabeledContent("Polisnummer", value: box.policyNumber.isEmpty ? "Onbekend" : box.policyNumber)
                    .textSelection(.enabled)
                ForEach(box.documents) { document in
                    Button(document.name, systemImage: "doc.text") { preview = garage.url(of: document.fileName) }
                        .swipeActions { Button("Verwijder", systemImage: "trash") { toDelete = document }.tint(.red) }
                }
                TextField("Naam van nieuw document", text: $documentName)
                AttachmentButtons { attachment in
                    let name = documentName.trimmingCharacters(in: .whitespaces)
                    if garage.addDocument(attachment, name: name.isEmpty ? "Document \(box.documents.count + 1)" : name) { documentName = "" }
                }
            } else {
                Button("Ontgrendel met Face ID", systemImage: "lock.fill") { Task { await unlock() } }
                if let lockMessage { Text(lockMessage).foregroundStyle(Color.warning) }
            }
        } header: {
            Text("Papieren")
        }
    }

    private func call(_ number: String) {
        let digits = number.filter { $0.isASCII && ($0.isNumber || $0 == "+") }
        if let url = URL(string: "tel:\(digits)") { openURL(url) }
    }

    private func unlock() async {
        lockMessage = nil
        switch await Self.authenticate() {
        case .some(true): isUnlocked = true
        case .some(false): break
        case .none: lockMessage = "Zet eerst een toegangscode op je iPhone."
        }
    }

    /// Ook met de toegangscode. `nil` als de iPhone niet te vergrendelen is.
    private nonisolated static func authenticate() async -> Bool? {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return nil }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Je papieren bekijken")) ?? false
    }
}

private struct GloveboxEditor: View {
    @Environment(GarageController.self) private var garage
    @Environment(\.dismiss) private var dismiss
    let showsPolicy: Bool
    @State private var box: Glovebox
    @State private var pressures: [String]

    init(box: Glovebox, showsPolicy: Bool) {
        self.showsPolicy = showsPolicy
        _box = State(initialValue: box)
        _pressures = State(initialValue: [box.frontNormal, box.rearNormal, box.frontLoaded, box.rearLoaded]
            .map { $0.map { GarageInput.text($0, decimals: 1) } ?? "" })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Bandenspanning") {
                    NumberField(title: "Voor, normaal", text: $pressures[0], unit: "bar")
                    NumberField(title: "Achter, normaal", text: $pressures[1], unit: "bar")
                    NumberField(title: "Voor, beladen", text: $pressures[2], unit: "bar")
                    NumberField(title: "Achter, beladen", text: $pressures[3], unit: "bar")
                }
                Section("Auto") {
                    TextRow(title: "Oliesoort", text: $box.oil)
                    TextRow(title: "Bandenmaat", text: $box.tireSize)
                }
                Section("Pechhulp") {
                    TextRow(title: "Naam", text: $box.assistanceName)
                    TextRow(title: "Telefoonnummer", text: $box.assistancePhone).keyboardType(.phonePad)
                }
                if showsPolicy {
                    Section("Verzekering") {
                        TextRow(title: "Verzekeraar", text: $box.insurer)
                        TextRow(title: "Polisnummer", text: $box.policyNumber).autocorrectionDisabled()
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Wijzig")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar", action: save).disabled(!pressures.allSatisfy { $0.isEmpty || Dutch.decimal($0) != nil })
                }
            }
        }
    }

    private func save() {
        var new = box
        new.frontNormal = Dutch.decimal(pressures[0])
        new.rearNormal = Dutch.decimal(pressures[1])
        new.frontLoaded = Dutch.decimal(pressures[2])
        new.rearLoaded = Dutch.decimal(pressures[3])
        // Documenten kunnen intussen zijn gewijzigd; die horen niet bij dit formulier.
        new.documents = garage.data.glovebox.documents
        if garage.save(new) { dismiss() }
    }
}
