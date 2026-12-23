import PoloCore
import SwiftUI

struct ChecklistScreen: View {
    @Environment(TripController.self) private var controller
    @AppStorage("checklistLand") private var code = "DE"
    /// Afgevinkte punten, met komma's ertussen.
    @AppStorage("checklist") private var done = ""

    private var country: Checklist { Checklist.countries.first { $0.code == code } ?? Checklist.countries[0] }
    private var items: [Checklist.Item] { country.items(companyCar: controller.car.isCompanyCar) }
    private var checked: Set<String> { Set(done.split(separator: ",").map(String.init)) }

    var body: some View {
        List {
            Section {
                Picker("Land", selection: $code) {
                    ForEach(Checklist.countries) { Text($0.name).tag($0.code) }
                }
            } footer: {
                Text("Regels veranderen. De link bij een punt is leidend. Voor een personenauto op benzine uit Nederland, gecontroleerd op \(Checklist.checkedOn).")
            }
            ForEach(Checklist.Topic.allCases, id: \.self) { topic in
                let group = items.filter { $0.topic == topic }
                if !group.isEmpty {
                    Section(topic.label) {
                        ForEach(group) { item in
                            ChecklistRow(item: item, isDone: checked.contains(item.id)) { toggle(item.id) }
                        }
                    }
                }
            }
            Section {
                Button("Begin opnieuw", systemImage: "arrow.counterclockwise") { reset() }
                    .disabled(!items.contains { checked.contains($0.id) })
            } footer: {
                Text("Haalt de vinkjes voor \(country.name) weg, voor een nieuwe reis.")
            }
        }
        .nightBackground()
        .navigationTitle("Reischecklist")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ id: String) {
        done = checked.symmetricDifference([id]).sorted().joined(separator: ",")
    }

    private func reset() {
        // Ook de punten voor de auto van de zaak, als die nu verborgen zijn.
        done = checked.subtracting(country.items(companyCar: true).map(\.id)).sorted().joined(separator: ",")
    }
}

private struct ChecklistRow: View {
    let item: Checklist.Item
    let isDone: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isDone ? Color.pilot : Color.muted).accessibilityHidden(true)
                    Text(item.text).multilineTextAlignment(.leading).foregroundStyle(Color.primary)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .accessibilityValue(isDone ? "Afgevinkt" : "Niet afgevinkt")
            if let source = item.source, let name = item.sourceName {
                Link("Bron: \(name)", destination: source).font(.caption)
            }
        }
        // Zonder eigen stijl zou een tik op de rij ook de link openen.
        .buttonStyle(.borderless)
    }
}
