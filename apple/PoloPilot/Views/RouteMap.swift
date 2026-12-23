import MapKit
import PoloCore
import SwiftUI

extension Place {
    /// Een zelf ingetypt adres heeft geen plek op de kaart.
    var coordinate: CLLocationCoordinate2D? {
        hasLocation ? CLLocationCoordinate2D(latitude: latitude, longitude: longitude) : nil
    }
}

extension Place {
    /// Opent de looproute in Apple Kaarten.
    @MainActor
    func walk() {
        guard let coordinate else { return }
        let item = MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
        item.name = "Mijn auto"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

extension RoutePoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// Een gereden rit met vertrek, aankomst, pauzes en tankbeurten.
struct RouteMap: View {
    let trip: Trip
    let route: Route
    let refuels: [Refuel]
    var isInteractive = true
    /// Op een minikaart volstaat de vereenvoudigde lijn. Markeringen rekenen met de volledige route.
    @State private var simplified: [[RoutePoint]] = []

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: isInteractive ? .all : []) {
            ForEach(Array((isInteractive ? route.segments : simplified).enumerated()), id: \.offset) { _, segment in
                MapPolyline(coordinates: segment.map(\.coordinate)).stroke(Color.pilot, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let start = Self.start(of: trip, route) { Marker("Vertrek", systemImage: "house.fill", coordinate: start).tint(.green) }
            ForEach(Array(trip.breaks.enumerated()), id: \.offset) { _, pause in
                if let point = route.point(at: pause.start) {
                    Marker("Pauze \(Dutch.duration(pause.seconds))", systemImage: "cup.and.saucer.fill", coordinate: point.coordinate).tint(.gray)
                }
            }
            ForEach(refuels) { refuel in
                if let coordinate = refuel.place?.coordinate ?? route.point(at: refuel.date)?.coordinate {
                    Marker("Getankt", systemImage: "fuelpump.fill", coordinate: coordinate).tint(.orange)
                }
            }
            if let end = Self.end(of: trip, route) { Marker("Aankomst", systemImage: "flag.checkered", coordinate: end).tint(.red) }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .task(id: route.points.last?.time) {
            guard !isInteractive else { return }
            let route = route
            simplified = await Task.detached { route.simplifiedSegments() }.value
        }
    }

    static func start(of trip: Trip, _ route: Route) -> CLLocationCoordinate2D? { trip.start?.coordinate ?? route.points.first?.coordinate }
    static func end(of trip: Trip, _ route: Route) -> CLLocationCoordinate2D? { trip.end?.coordinate ?? route.points.last?.coordinate }
}

struct RouteMapScreen: View {
    @Environment(\.dismiss) private var dismiss
    let trip: Trip
    let route: Route
    let refuels: [Refuel]

    var body: some View {
        NavigationStack {
            RouteMap(trip: trip, route: route, refuels: refuels)
                .navigationTitle(Dutch.day(trip.startedAt))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit", role: .close) { dismiss() } } }
        }
    }
}
