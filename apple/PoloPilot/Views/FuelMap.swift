import MapKit
import PoloCore
import SwiftUI

extension FuelStation {
    var detail: String {
        var parts = ["\(Dutch.number(distanceKm, decimals: 1)) km", product]
        if let updatedAt { parts.append(FuelAge.label(updatedAt, now: Date())) }
        return parts.joined(separator: " · ")
    }

    /// Dezelfde acties in de lijst en op de kaart.
    @MainActor
    @ViewBuilder
    func actions(openURL: OpenURLAction, use: @escaping () -> Void) -> some View {
        Button("Route in Apple Kaarten", systemImage: "map") {
            let item = MKMapItem(location: CLLocation(latitude: latitude, longitude: longitude), address: nil)
            item.name = name
            item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        }
        Button("Route in Google Maps", systemImage: "arrow.triangle.turn.up.right.diamond") {
            if let url = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(latitude),\(longitude)&travelmode=driving") {
                openURL(url)
            }
        }
        Button("Gebruik prijs in vergelijking", systemImage: "equal.circle", action: use)
    }
}

/// Stations met hun prijs op de kaart.
struct FuelMap: View {
    let stations: [FuelStation]
    let use: (FuelStation) -> Void
    @Environment(\.openURL) private var openURL
    @State private var selected: FuelStation?
    @State private var showsActions = false

    var body: some View {
        let lowest = stations.compactMap(\.price).min()
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            UserAnnotation()
            // Omgekeerd, zodat de goedkoopste bovenop ligt.
            ForEach(Array(stations.reversed())) { station in
                Annotation(station.name, coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude),
                           anchor: .bottom) {
                    Button {
                        selected = station
                        showsActions = true
                    } label: {
                        PriceMarker(price: station.price, isCheapest: station.price == lowest)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label(station, isCheapest: station.price == lowest))
                }
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 360)
        .confirmationDialog(selected?.name ?? "", isPresented: $showsActions, titleVisibility: .visible, presenting: selected) { station in
            station.actions(openURL: openURL) { use(station) }
        } message: { station in
            Text("\(station.price.map { Dutch.euro($0, decimals: 3) } ?? "Prijs onbekend")\n\(station.address)\n\(station.detail)")
        }
    }

    private func label(_ station: FuelStation, isCheapest: Bool) -> String {
        let price = station.price.map { Dutch.euro($0, decimals: 3) } ?? "prijs onbekend"
        return "\(isCheapest ? "Goedkoopste, " : "")\(station.name), \(price), \(station.detail)"
    }
}

private struct PriceMarker: View {
    let price: Double?
    let isCheapest: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if isCheapest { Image(systemName: "star.fill") }
                Text(price.map { Dutch.number($0, decimals: 3) } ?? "?").monospacedDigit()
            }
            .font(isCheapest ? .headline : .subheadline.bold())
            .padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(isCheapest ? Color.night : Color.primary)
            .background(isCheapest ? Color.pilot : Color.night, in: .capsule)
            .overlay { Capsule().stroke(Color.pilot, lineWidth: 1.5) }
            Image(systemName: "arrowtriangle.down.fill").font(.caption2).foregroundStyle(Color.pilot)
        }
        .frame(minWidth: 44, minHeight: 44, alignment: .bottom)
        .contentShape(.rect)
    }
}
