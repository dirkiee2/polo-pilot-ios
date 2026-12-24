import PoloCore
import SwiftUI

/// Automatische ritten in één lijst nakijken: privé of zakelijk, en dan alles in één keer bewaren.
struct ReviewScreen: View {
    @Environment(TripController.self) private var controller
    /// Alleen wat je zelf omzette. Blijft staan als je een rit bekijkt.
    @State private var choices: [UUID: TripPurpose] = [:]

    var body: some View {
        let open = controller.trips.filter(\.needsReview).sorted { $0.startedAt > $1.startedAt }
        Group {
            if open.isEmpty {
                ContentUnavailableView("Alles nagekeken", systemImage: "checkmark.circle",
                                       description: Text("Nieuwe automatische ritten verschijnen hier."))
            } else {
                List {
                    Section {
                        Text("Het voorstel staat al aan. Pas aan wat niet klopt.").font(.subheadline).foregroundStyle(Color.muted)
                    }
                    ForEach(open) { trip in
                        Section {
                            NavigationLink(value: LogRoute.trip(trip.id)) { ReviewRow(trip: trip) }
                            Picker("Soort rit van \(Dutch.day(trip.startedAt)) om \(Dutch.clock(trip.startedAt))", selection: purpose(of: trip)) {
                                ForEach(TripPurpose.allCases, id: \.self) { Text($0.label) }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                // Altijd in beeld, ook bij een lange lijst.
                .safeAreaBar(edge: .bottom) {
                    Button {
                        confirm(open)
                    } label: {
                        Text("Alles klopt").font(.headline).foregroundStyle(Color.night).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
            }
        }
        .background(Color.night)
        .navigationTitle("Nakijken")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func proposal(_ trip: Trip) -> TripPurpose {
        choices[trip.id] ?? TripReview.proposal(for: trip, places: controller.places, history: controller.trips)
    }

    private func purpose(of trip: Trip) -> Binding<TripPurpose> {
        Binding(get: { proposal(trip) }, set: { choices[trip.id] = $0 })
    }

    private func confirm(_ open: [Trip]) {
        let purposes = Dictionary(open.map { ($0.id, proposal($0)) }, uniquingKeysWith: { first, _ in first })
        if controller.confirmReview(purposes) { choices = [:] }
    }
}

private struct ReviewRow: View {
    @Environment(TripController.self) private var controller
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(Dutch.relativeDay(trip.startedAt, now: Date(), calendar: .current)) · \(Dutch.times(trip.startedAt, trip.endedAt))")
                    .font(.headline).monospacedDigit()
                Spacer()
                Text("\(Dutch.number(trip.distanceKm)) km").font(.headline).monospacedDigit()
            }
            Text("Van \(name(trip.start))").font(.subheadline)
            Text("Naar \(name(trip.end))").font(.subheadline)
            if trip.endMissing == true {
                Label("Einde niet opgenomen", systemImage: "exclamationmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(Color.warning)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func name(_ place: Place?) -> String { PlaceRules.label(place, in: controller.places) ?? "onbekend" }
}
