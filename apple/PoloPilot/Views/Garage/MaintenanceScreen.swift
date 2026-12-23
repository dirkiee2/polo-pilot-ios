import PhotosUI
import PoloCore
import QuickLook
import SwiftUI

struct MaintenanceScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(GarageController.self) private var garage
    @Environment(Settings.self) private var settings
    @State private var isDenied = false
    @State private var sheet: Sheet?
    @State private var toDelete: MaintenanceEntry?

    private enum Sheet: Identifiable {
        case entry(MaintenanceEntry?), next
        var id: String {
            switch self {
            case .entry(let entry): entry?.id.uuidString ?? "nieuw"
            case .next: "volgende"
            }
        }
    }

    var body: some View {
        List {
            upcoming
            tires
            timeline
            reminders
        }
        .nightBackground()
        .navigationTitle("Onderhoud")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Voeg iets toe", systemImage: "plus") { sheet = .entry(nil) } }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .entry(let entry): MaintenanceEditor(entry: entry) { askNext() }
            case .next: NextServiceSheet(car: controller.car)
            }
        }
        .alert("Verwijderen?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { entry in
            Button("Verwijder", role: .destructive) { garage.delete(entry) }
            Button("Annuleer", role: .cancel) {}
        } message: { entry in
            Text("\(entry.kind.label) van \(Dutch.day(entry.date)) verdwijnt, met de bijlagen.")
        }
    }

    /// Na een beurt meteen vragen naar de volgende. Even wachten tot het invoerscherm weg is.
    private func askNext() {
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            sheet = .next
        }
    }

    private var upcoming: some View {
        let car = controller.car, now = Date(), calendar = Calendar.current
        let service = GarageReminders.serviceStatus(ServicePlan(car: car), odometer: controller.suggestedOdometer, now: now, calendar: calendar)
        let parts = [car.serviceKm.map { "bij \(Dutch.number(Double($0))) km" }, car.serviceDate.map { "op \(Dutch.day($0))" }].compactMap { $0 }
        return Section("Wat eraan komt") {
            LabeledContent("APK") {
                VStack(alignment: .trailing) {
                    Text(car.inspectionDue.map { Dutch.day($0) } ?? "Onbekend")
                    if let due = car.inspectionDue { StatusLabel(status: GarageReminders.inspectionStatus(due, now: now, calendar: calendar)) }
                }
            }
            LabeledContent("Volgende beurt") {
                VStack(alignment: .trailing) {
                    Text(parts.isEmpty ? "Onbekend" : parts.joined(separator: " of "))
                    if let service { StatusLabel(status: service) }
                }
            }
            Button("Wijzig volgende beurt") { sheet = .next }
        }
    }

    private var reminders: some View {
        Section {
            Toggle("Herinner mij aan APK en onderhoud", isOn: Binding(get: { settings.garageReminders }, set: { on in
                Task { isDenied = !(await controller.setGarageReminders(on)) }
            }))
        } footer: {
            Text(isDenied ? "Meldingen staan uit. Zet ze aan in Instellingen op je iPhone, bij Polo Pilot." : "Een melding om 10:00, ruim op tijd.")
                .foregroundStyle(isDenied ? Color.warning : Color.muted)
        }
    }

    @ViewBuilder private var tires: some View {
        if let entry = garage.data.entries.first(where: { $0.treadDepths?.count == 4 }), let depths = entry.treadDepths {
            Section {
                ForEach(depths.indices, id: \.self) { index in
                    LabeledContent(TreadText.positions[index], value: "\(Dutch.number(depths[index], decimals: 1)) mm")
                }
                if let verdict = Tread.verdict(depths) { TreadText(verdict: verdict) }
            } header: {
                Text("Profieldiepte op \(Dutch.day(entry.date))")
            }
        }
    }

    private var timeline: some View {
        Section("Logboek") {
            if garage.data.entries.isEmpty {
                Text("Nog niets genoteerd. Voeg een beurt, APK of reparatie toe met de plusknop.").foregroundStyle(Color.muted)
            }
            ForEach(garage.data.entries) { entry in
                Button { sheet = .entry(entry) } label: { MaintenanceRow(entry: entry) }
                    .swipeActions { Button("Verwijder", systemImage: "trash") { toDelete = entry }.tint(.red) }
            }
        }
    }
}

/// Stand in kleur én tekst.
struct StatusLabel: View {
    let status: DueStatus
    /// Eigen woorden, als "Te laat" niet past.
    var text: String?

    var body: some View {
        // Geen `Label`: die lijnt in een lijst uit op de pictogrammen van andere regels.
        HStack(spacing: 4) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text ?? status.label)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
    }

    private var symbol: String {
        switch status {
        case .good: "checkmark.circle.fill"
        case .soon: "clock.fill"
        case .late: "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch status {
        case .good: .good
        case .soon: .warning
        case .late: .late
        }
    }
}

private struct TreadText: View {
    static let positions = ["Links voor", "Rechts voor", "Links achter", "Rechts achter"]
    let verdict: Tread.Verdict

    var body: some View {
        switch verdict {
        case .illegal:
            Label("Onder het wettelijke minimum van 1,6 mm. Vervang deze band nu.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.warning)
        case .replace: Text("Vervangen aangeraden. Dat geldt ook voor zomerbanden vanaf 2 mm.").foregroundStyle(Color.warning)
        case .replaceWinter: Text("Zijn dit winterbanden? Dan is vervangen aangeraden vanaf 4 mm.")
        case .fine: Text("Genoeg profiel.")
        }
    }
}

private struct MaintenanceRow: View {
    let entry: MaintenanceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.kind.label).font(.headline)
                Spacer()
                if let cost = entry.cost { Text(Dutch.euro(cost)).font(.headline).monospacedDigit() }
            }
            Text([Dutch.day(entry.date), entry.odometer.map { "\(Dutch.number(Double($0))) km" }, entry.garage.isEmpty ? nil : entry.garage]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Color.muted)
            if !entry.note.isEmpty { Text(entry.note).font(.subheadline).lineLimit(2) }
            if !entry.attachments.isEmpty {
                Label(entry.attachments.count == 1 ? "1 bijlage" : "\(entry.attachments.count) bijlagen", systemImage: "paperclip")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        }
        .foregroundStyle(Color.primary)
        .accessibilityElement(children: .combine)
    }
}

private struct MaintenanceEditor: View {
    @Environment(GarageController.self) private var garage
    @Environment(\.dismiss) private var dismiss
    private let original: MaintenanceEntry?
    private let savedService: () -> Void
    @State private var kind: MaintenanceEntry.Kind
    @State private var date: Date
    @State private var odometer: String
    @State private var cost: String
    @State private var shop: String
    @State private var note: String
    @State private var tread: [String]
    @State private var attachments: [String]
    @State private var added: [PendingAttachment] = []
    @State private var preview: URL?

    init(entry: MaintenanceEntry?, savedService: @escaping () -> Void) {
        original = entry
        self.savedService = savedService
        _kind = State(initialValue: entry?.kind ?? .service)
        _date = State(initialValue: entry?.date ?? Date())
        _odometer = State(initialValue: entry?.odometer.map(String.init) ?? "")
        _cost = State(initialValue: entry?.cost.map { GarageInput.text($0) } ?? "")
        _shop = State(initialValue: entry?.garage ?? "")
        _note = State(initialValue: entry?.note ?? "")
        _tread = State(initialValue: entry?.treadDepths.map { $0.map { GarageInput.text($0, decimals: 1) } } ?? ["", "", "", ""])
        _attachments = State(initialValue: entry?.attachments ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Soort", selection: $kind) {
                        ForEach(MaintenanceEntry.Kind.allCases, id: \.self) { Text($0.label) }
                    }
                    DatePicker("Datum", selection: $date, in: ...Date(), displayedComponents: .date)
                    NumberField(title: "Kilometerstand", text: $odometer, unit: "km", whole: true)
                    NumberField(title: "Kosten", text: $cost, unit: "€")
                    TextRow(title: "Garage", text: $shop)
                    TextField("Notitie", text: $note, axis: .vertical)
                }
                if kind == .tires { treadFields }
                attachmentSection
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(original == nil ? "Nieuw" : "Wijzig")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Bewaar", action: save).disabled(!isValid) }
            }
            .quickLookPreview($preview)
        }
        // Wegvegen zou de invoer en de gekozen bijlagen kwijtmaken.
        .interactiveDismissDisabled()
    }

    private var treadFields: some View {
        Section {
            ForEach(TreadText.positions.indices, id: \.self) { index in
                NumberField(title: TreadText.positions[index], text: $tread[index], unit: "mm")
            }
        } header: {
            Text("Profieldiepte")
        } footer: {
            Text("Vul alle vier de banden in, of geen.")
        }
    }

    private var attachmentSection: some View {
        Section("Factuur of foto") {
            ForEach(Array(attachments.enumerated()), id: \.element) { index, name in
                Button("Bijlage \(index + 1)", systemImage: name.hasSuffix(".pdf") ? "doc.richtext" : "photo") {
                    if !added.contains(where: { $0.fileName == name }) { preview = garage.url(of: name) }
                }
                .swipeActions { Button("Verwijder", systemImage: "trash") { attachments.removeAll { $0 == name } }.tint(.red) }
            }
            AttachmentButtons { attachment in
                added.append(attachment)
                attachments.append(attachment.fileName)
            }
        }
    }

    private var depths: [Double]? {
        let values = tread.compactMap(Dutch.decimal)
        return values.count == 4 ? values : nil
    }

    private var isValid: Bool {
        (odometer.isEmpty || Dutch.whole(odometer) != nil) && (cost.isEmpty || Dutch.decimal(cost) != nil)
            && (kind != .tires || tread.allSatisfy(\.isEmpty) || depths != nil)
    }

    private func save() {
        let entry = MaintenanceEntry(id: original?.id ?? UUID(), date: date, kind: kind, odometer: Dutch.whole(odometer), cost: Dutch.decimal(cost),
                                     garage: shop.trimmingCharacters(in: .whitespaces), note: note,
                                     treadDepths: kind == .tires ? depths : nil, attachments: attachments)
        guard garage.save(entry, adding: added) else { return }
        dismiss()
        if original == nil, kind == .service { savedService() }
    }
}

/// De volgende beurt, op kilometers, datum of allebei.
private struct NextServiceSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @State private var km: String
    @State private var date: Date?

    init(car: Car) {
        _km = State(initialValue: car.serviceKm.map(String.init) ?? "")
        _date = State(initialValue: car.serviceDate)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(title: "Bij kilometerstand", text: $km, unit: "km", whole: true)
                    Toggle("Op datum", isOn: Binding(get: { date != nil }, set: { date = $0 ? date ?? Calendar.current.date(byAdding: .year, value: 1, to: Date()) : nil }))
                    if let value = date {
                        DatePicker("Uiterlijk", selection: Binding(get: { value }, set: { date = $0 }), displayedComponents: .date)
                    }
                } footer: {
                    Text("Kijk in je onderhoudsboekje of op het display van de auto. Weet je het niet, laat het dan leeg.")
                }
            }
            .navigationTitle("Volgende beurt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Sluit", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar") {
                        var car = controller.car
                        car.serviceKm = Dutch.whole(km)
                        car.serviceDate = date
                        controller.save(car)
                        dismiss()
                    }
                    .disabled(!km.isEmpty && Dutch.whole(km) == nil)
                }
            }
        }
    }
}
