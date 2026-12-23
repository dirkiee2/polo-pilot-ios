import MapKit
import PoloCore
import SwiftUI

extension KnownPlace.Kind {
    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .work: "briefcase.fill"
        case .other: "mappin"
        }
    }
}

extension KnownPlace {
    /// Een nog naamloze plek op dit punt, om in het invoerscherm af te maken.
    static func new(at place: Place) -> KnownPlace {
        KnownPlace(name: "", latitude: place.latitude, longitude: place.longitude)
    }
}

struct PlacesScreen: View {
    @Environment(TripController.self) private var controller
    @State private var editing: KnownPlace?
    @State private var placeToDelete: KnownPlace?
    @State private var isLocating = false
    @State private var locationFailed = false

    var body: some View {
        List {
            suggestionSection
            placeSection
            addSection
        }
        .nightBackground()
        .navigationTitle("Vaste plekken")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { PlaceEditor(place: $0) }
        .alert("Plek verwijderen?", isPresented: Binding(get: { placeToDelete != nil }, set: { if !$0 { placeToDelete = nil } }),
               presenting: placeToDelete) { place in
            Button("Verwijder", role: .destructive) { controller.delete(place) }
            Button("Annuleer", role: .cancel) {}
        } message: { place in
            Text("\(place.name) verdwijnt uit je plekken. Je ritten blijven staan.")
        }
    }

    @ViewBuilder private var suggestionSection: some View {
        let suggestions = PlaceRules.suggestions(trips: controller.trips, known: controller.places)
        if !suggestions.isEmpty {
            Section {
                ForEach(Array(suggestions.prefix(3).enumerated()), id: \.offset) { _, place in
                    Button(place.address ?? "Plek zonder adres", systemImage: "plus.circle.fill") { editing = .new(at: place) }
                }
            } header: {
                Text("Voorstellen")
            } footer: {
                Text("Hier kom je vaak. Geef deze plek een naam.")
            }
        }
    }

    private var placeSection: some View {
        Section {
            if controller.places.isEmpty {
                Text("Nog geen vaste plekken.").foregroundStyle(Color.muted)
            }
            ForEach(controller.places) { place in
                Button { editing = place } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).foregroundStyle(Color.primary)
                            Text("\(place.kind.label) · straal \(Int(place.radius)) m").font(.caption).foregroundStyle(Color.muted)
                        }
                    } icon: {
                        Image(systemName: place.kind.symbol)
                    }
                }
                .swipeActions {
                    Button("Verwijder", systemImage: "trash") { placeToDelete = place }.tint(.red)
                }
            }
        } footer: {
            Text("Ritten tonen de naam van je plek. Van huis naar werk stelt de app zakelijk voor.")
        }
    }

    private var addSection: some View {
        Section {
            Button("Voeg deze plek toe", systemImage: "location.fill") { addHere() }
                .disabled(isLocating)
            if !arrivals.isEmpty {
                Menu("Kies een aankomst van een rit", systemImage: "flag.checkered") {
                    ForEach(arrivals, id: \.id) { arrival in
                        Button(arrival.title) { editing = .new(at: arrival.place) }
                    }
                }
            }
        } footer: {
            if locationFailed { Text("Je plek is nu niet te bepalen. Probeer het later opnieuw.").foregroundStyle(Color.warning) }
        }
    }

    /// De laatste aankomsten die nog geen naam hebben, elke plek één keer.
    private var arrivals: [(id: UUID, title: String, place: Place)] {
        var result: [(id: UUID, title: String, place: Place)] = []
        var seen: [KnownPlace] = controller.places
        for trip in controller.trips {
            guard result.count < 8, let end = trip.end, end.hasLocation, PlaceRules.match(end, in: seen) == nil else { continue }
            seen.append(.new(at: end))
            result.append((trip.id, end.address ?? "Aankomst op \(Dutch.day(trip.startedAt))", end))
        }
        return result
    }

    private func addHere() {
        isLocating = true
        locationFailed = false
        Task {
            if let location = await controller.currentLocation() {
                editing = .new(at: Place(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude))
            } else {
                locationFailed = true
            }
            isLocating = false
        }
    }
}

/// Naam, soort en straal van een nieuwe of bestaande plek.
struct PlaceEditor: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @State private var draft: KnownPlace

    init(place: KnownPlace) {
        _draft = State(initialValue: place)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PlaceMap(place: draft)
                        .frame(height: 240)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    TextField("Naam", text: $draft.name)
                    Picker("Soort plek", selection: $draft.kind) {
                        ForEach(KnownPlace.Kind.allCases, id: \.self) { Label($0.label, systemImage: $0.symbol) }
                    }
                    Stepper("Straal \(Int(draft.radius)) m", value: $draft.radius, in: 50...500, step: 25)
                } footer: {
                    Text("Een rit die binnen deze cirkel begint of eindigt, krijgt deze naam.")
                }
            }
            .navigationTitle("Vaste plek")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar") { save() }.disabled(name.isEmpty)
                }
            }
            .onChange(of: draft.kind) { old, new in
                // Thuis en Werk hoef je niet zelf te typen.
                if name.isEmpty || name == old.label { draft.name = new == .other ? "" : new.label }
            }
        }
    }

    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        var place = draft
        place.name = name
        if controller.save(place) { dismiss() }
    }
}

private struct PlaceMap: View {
    let place: KnownPlace

    var body: some View {
        let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        Map(initialPosition: .region(MKCoordinateRegion(center: center, latitudinalMeters: 1200, longitudinalMeters: 1200))) {
            MapCircle(center: center, radius: place.radius)
                .foregroundStyle(Color.pilot.opacity(0.25))
                .stroke(Color.pilot, lineWidth: 2)
            Marker(place.name.isEmpty ? "Deze plek" : place.name, systemImage: place.kind.symbol, coordinate: center)
        }
        .mapStyle(.standard)
        .accessibilityLabel("Kaart van de plek met een straal van \(Int(place.radius)) meter")
    }
}
