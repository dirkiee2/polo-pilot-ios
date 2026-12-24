import PoloCore
import SwiftUI

/// De prullenbak: ritten die je nog 30 dagen kunt terughalen.
struct DeletedTripsScreen: View {
    @Environment(TripController.self) private var controller
    @State private var confirmsEmpty = false

    var body: some View {
        List {
            if !controller.deletedTrips.isEmpty {
                Section {
                    ForEach(controller.deletedTrips) { row($0) }
                } footer: {
                    Text("Na 30 dagen verdwijnt een rit definitief, met de route. Verwijderde ritten staan niet in de back-up.")
                }
            }
        }
        .overlay {
            if controller.deletedTrips.isEmpty {
                ContentUnavailableView("Niets verwijderd", systemImage: "trash", description: Text("Een verwijderde rit kun je hier 30 dagen terughalen."))
            }
        }
        .nightBackground()
        .navigationTitle("Verwijderde ritten")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !controller.deletedTrips.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Leeg nu") { confirmsEmpty = true }
                }
            }
        }
        .alert("Prullenbak legen?", isPresented: $confirmsEmpty) {
            Button("Leeg nu", role: .destructive) { controller.emptyDeleted() }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Deze ritten en hun routes verdwijnen voorgoed.")
        }
    }

    private func row(_ deleted: DeletedTrip) -> some View {
        let trip = deleted.trip
        let days = deleted.daysLeft(now: Date())
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(Dutch.day(trip.startedAt)), \(times(trip))").font(.headline)
                    Spacer()
                    Text("\(Dutch.number(trip.distanceKm)) km").font(.headline).monospacedDigit()
                }
                Text("\(name(trip.start) ?? "Onbekend vertrek") → \(name(trip.end) ?? "onbekende aankomst")")
                    .font(.subheadline).foregroundStyle(Color.muted)
                Text(days == 1 ? "nog 1 dag" : "nog \(days) dagen").font(.caption).foregroundStyle(Color.muted)
                if overlaps(trip) {
                    Text("Er staat al een rit in deze tijd. Terugzetten telt dan dubbel.")
                        .font(.caption).foregroundStyle(Color.warning)
                }
            }
            .accessibilityElement(children: .combine)
            Button("Zet terug", systemImage: "arrow.uturn.backward") { controller.restoreDeleted(deleted.id) }
                .buttonStyle(.borderless)
        }
    }

    private func overlaps(_ trip: Trip) -> Bool {
        !TripEditing.overlapping(trip.id, start: trip.startedAt, end: trip.endedAt ?? trip.startedAt, in: controller.trips).isEmpty
    }

    private func times(_ trip: Trip) -> String {
        Dutch.clock(trip.startedAt) + (trip.endedAt.map { " tot \(Dutch.clock($0))" } ?? "")
    }

    private func name(_ place: Place?) -> String? { PlaceRules.label(place, in: controller.places) }
}
