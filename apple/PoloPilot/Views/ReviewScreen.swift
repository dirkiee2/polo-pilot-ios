import PoloCore
import SwiftUI

/// Automatische ritten één voor één nakijken: privé of zakelijk.
struct ReviewScreen: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        let open = controller.trips.filter(\.needsReview).sorted { $0.startedAt > $1.startedAt }
        Group {
            if let trip = open.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(open.count == 1 ? "Nog 1 rit" : "Nog \(open.count) ritten")
                            .font(.subheadline).foregroundStyle(Color.muted)
                        ReviewCard(trip: trip)
                        NavigationLink(value: LogRoute.trip(trip.id)) {
                            Label("Bekijk rit", systemImage: "map").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        choices(for: trip)
                    }
                    .padding()
                }
            } else {
                ContentUnavailableView("Alles nagekeken", systemImage: "checkmark.circle",
                                       description: Text("Nieuwe automatische ritten verschijnen hier."))
            }
        }
        .background(Color.night)
        .navigationTitle("Nakijken")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choices(for trip: Trip) -> some View {
        let suggestion = PlaceRules.suggestedPurpose(for: trip, places: controller.places, history: controller.trips)
        return HStack(spacing: 12) {
            ForEach(TripPurpose.allCases, id: \.self) { purpose in
                choice(purpose, isSuggested: purpose == suggestion, for: trip)
            }
        }
    }

    private func choice(_ purpose: TripPurpose, isSuggested: Bool, for trip: Trip) -> some View {
        Button {
            controller.edit(trip.id) {
                $0.purpose = purpose
                $0.needsReview = false
            }
        } label: {
            VStack(spacing: 2) {
                Text(purpose.label).font(.title3.bold())
                if isSuggested { Label("Voorstel", systemImage: "sparkles").font(.caption) }
            }
            .foregroundStyle(isSuggested ? Color.night : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent)
        .tint(isSuggested ? Color.pilot : Color.primary.opacity(0.15))
    }
}

private struct ReviewCard: View {
    @Environment(TripController.self) private var controller
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(Dutch.day(trip.startedAt)) · \(times)").font(.headline)
            place("Van", trip.start)
            place("Naar", trip.end)
            Text("\(Dutch.number(trip.distanceKm, decimals: 1)) km").font(.largeTitle.bold()).monospacedDigit()
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private var times: String {
        Dutch.clock(trip.startedAt) + (trip.endedAt.map { " tot \(Dutch.clock($0))" } ?? "")
    }

    private func place(_ title: String, _ place: Place?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Color.muted)
            Text(PlaceRules.label(place, in: controller.places) ?? "Onbekend").font(.title3)
        }
    }
}
