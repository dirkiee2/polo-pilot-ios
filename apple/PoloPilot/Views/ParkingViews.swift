import MapKit
import PhotosUI
import PoloCore
import SwiftUI

/// Kleine kaart op het beginscherm.
struct ParkingCard: View {
    @Environment(TripController.self) private var controller
    let parking: Parking
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ParkingMap(place: parking.place).frame(height: 110).allowsHitTesting(false).accessibilityHidden(true)
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title(at: context.date)).font(.headline)
                        if let detail = [parking.spotText, parking.timeLeftText(at: context.date)].compactMap({ $0 }).joinedIfAny {
                            Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    .padding(16)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.08))
            .clipShape(.rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private func title(at now: Date) -> String {
        let today = Calendar.current.isDate(parking.parkedAt, inSameDayAs: now)
        let since = today ? Dutch.clock(parking.parkedAt) : "\(Dutch.day(parking.parkedAt)) \(Dutch.clock(parking.parkedAt))"
        return ["Geparkeerd", controller.label(of: parking), "sinds \(since)"].compactMap { $0 }.joined(separator: " · ")
    }
}

private extension Array where Element == String {
    var joinedIfAny: String? { isEmpty ? nil : joined(separator: " · ") }
}

extension TripController {
    /// De naam van de vaste plek, anders het adres. Dat adres wordt pas na de rit opgezocht.
    func label(of parking: Parking) -> String? {
        let place = trips.first { $0.id == parking.tripID }?.end ?? parking.place
        return PlaceRules.label(place, in: places)
    }
}

private struct ParkingMap: View {
    let place: Place

    var body: some View {
        if let coordinate = place.coordinate {
            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 300, longitudinalMeters: 300)),
                interactionModes: []) {
                Marker("Mijn auto", systemImage: "car.fill", coordinate: coordinate).tint(Color.pilot)
            }
            .id("\(place.latitude),\(place.longitude)")
        }
    }
}

struct ParkingSheet: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let parking = controller.parking.current {
                    ParkingForm(parking: parking).id(parking.parkedAt)
                } else {
                    ContentUnavailableView("Geen parkeerplek", systemImage: "parkingsign.circle")
                }
            }
            .navigationTitle("Parkeerplek")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } } }
        }
    }
}

private struct ParkingForm: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    let parking: Parking
    @State private var level: String
    @State private var spot: String
    @State private var note: String
    @State private var picked: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var mayNotify = true

    init(parking: Parking) {
        self.parking = parking
        _level = State(initialValue: parking.level ?? "")
        _spot = State(initialValue: parking.spot ?? "")
        _note = State(initialValue: parking.note ?? "")
    }

    var body: some View {
        Form {
            whereSection
            Section("Plek") {
                TextField("Etage", text: $level)
                TextField("Vak", text: $spot)
                TextField("Notitie", text: $note, axis: .vertical)
            }
            photoSection
            timeSection
            Section {
                Button("Wis de parkeerplek", systemImage: "trash", role: .destructive) {
                    controller.parking.clear()
                    dismiss()
                }
            }
            if let problem = controller.parking.problem { Text(problem).foregroundStyle(Color.warning) }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { photo = controller.parking.photo().flatMap(UIImage.init) }
        .onChange(of: level) { change { $0.level = level.isEmpty ? nil : level } }
        .onChange(of: spot) { change { $0.spot = spot.isEmpty ? nil : spot } }
        .onChange(of: note) { change { $0.note = note.isEmpty ? nil : note } }
        .onChange(of: picked) { Task { await usePhoto() } }
    }

    private var whereSection: some View {
        Section {
            ParkingMap(place: parking.place).frame(height: 180).listRowInsets(EdgeInsets()).accessibilityLabel("Kaart met je auto")
            if let label = controller.label(of: parking) { Text(label) }
            LabeledContent("Geparkeerd", value: "\(Dutch.day(parking.parkedAt)) om \(Dutch.clock(parking.parkedAt))")
            Button("Loop naar de auto", systemImage: "figure.walk") { parking.place.walk() }
        }
    }

    private var photoSection: some View {
        Section {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 240).accessibilityLabel("Foto van je parkeerplek")
            }
            PhotosPicker(selection: $picked, matching: .images) { Label("Kies een foto", systemImage: "photo") }
            if photo != nil {
                Button("Verwijder de foto", systemImage: "trash", role: .destructive) {
                    if controller.parking.setPhoto(nil) { photo = nil }
                }
            }
        } header: {
            Text("Foto")
        } footer: {
            Text("Maak de foto met de camera en kies hem hier.")
        }
    }

    private var timeSection: some View {
        Section {
            Toggle("Parkeertijd instellen", isOn: Binding(get: { parking.expiresAt != nil }, set: { setTimer($0) }))
            if let expires = parking.expiresAt {
                DatePicker("Tot", selection: Binding(get: { expires }, set: { date in change { $0.expiresAt = date } }))
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(parking.timeLeftText(at: context.date) ?? "")
                }
            }
        } header: {
            Text("Parkeertijd")
        } footer: {
            Text(mayNotify ? "Je krijgt een melding 15 minuten vooraf en op tijd." : "Meldingen staan uit. Zet ze aan in de app Instellingen.")
        }
    }

    private func change(_ edit: (inout Parking) -> Void) {
        guard var current = controller.parking.current else { return }
        edit(&current)
        controller.parking.save(current)
    }

    private func setTimer(_ on: Bool) {
        change { $0.expiresAt = on ? Date().addingTimeInterval(3600) : nil }
        guard on else { return }
        Task { mayNotify = await controller.testPermission() }
    }

    private func usePhoto() async {
        guard let picked else { return }
        defer { self.picked = nil }
        guard let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            controller.parking.problem = "Deze foto is niet te openen."
            return
        }
        // Kleiner is genoeg om de plek te herkennen.
        let scale = min(1, 1600 / max(image.size.width, image.size.height, 1))
        let small = image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale)) ?? image
        if let jpeg = small.jpegData(compressionQuality: 0.8), controller.parking.setPhoto(jpeg) { photo = small }
    }
}
