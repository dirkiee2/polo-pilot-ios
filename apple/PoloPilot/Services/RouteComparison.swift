import CoreLocation
@preconcurrency import MapKit
import Observation
import PoloCore

/// Zoekt een bestemming en meet per station de omweg. Alleen als de gebruiker erom vraagt.
/// Vertrekpunt, stations en bestemming gaan daarvoor naar Apple Kaarten.
@MainActor
@Observable
final class RouteComparison {
    private(set) var options: [DetourRanking.Option] = []
    private(set) var choices: [Place] = []
    private(set) var message: String?
    private(set) var isBusy = false
    /// Uitleg over wat wel en niet is vergeleken.
    private(set) var notes: [String] = []
    private var task: Task<Void, Never>?

    func reset() {
        task?.cancel()
        task = nil
        (options, choices, notes, message, isBusy) = ([], [], [], nil, false)
    }

    func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        reset()
        isBusy = true
        task = Task {
            let found = await Self.places(query)
            guard !Task.isCancelled else { return }
            choices = found
            if found.isEmpty { message = "Niets gevonden. Probeer een adres of plaatsnaam." }
            isBusy = false
        }
    }

    /// Zonder bestemming rekent de app heen en terug naar waar je nu bent.
    func compare(_ stations: [FuelStation], grade: FuelGrade, destination: Place?, using controller: TripController) {
        reset()
        let selection = DetourRanking.candidates(stations, grade: grade)
        guard selection.stations.count >= 2 else {
            message = stations.isEmpty ? "Zoek eerst prijzen in de buurt."
                : "Er valt niets te vergelijken: er zijn geen twee stations met dezelfde benzine en een prijs."
            return
        }
        isBusy = true
        task = Task {
            await measure(selection, destination: destination, using: controller)
            if !Task.isCancelled { isBusy = false }
        }
    }

    private func measure(_ selection: DetourRanking.Selection, destination: Place?, using controller: TripController) async {
        guard let location = await controller.currentLocation() else {
            if !Task.isCancelled { message = "Je locatie is niet beschikbaar. Sta locatie toe in Instellingen." }
            return
        }
        guard !Task.isCancelled else { return }
        let start = Place(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let end = destination ?? start
        var direct = (km: 0.0, minutes: 0.0)
        if destination != nil {
            guard let leg = await Self.leg(from: start, to: end) else {
                if !Task.isCancelled { message = "Een route naar je bestemming berekenen lukt nu niet." }
                return
            }
            direct = leg
        }
        var found: [DetourRanking.Option] = [], failed: [String] = []
        // Na elkaar: hooguit 11 aanvragen, en zo blijft stoppen mogelijk.
        for station in selection.stations {
            guard !Task.isCancelled else { return }
            let stop = Place(latitude: station.latitude, longitude: station.longitude)
            guard let there = await Self.leg(from: start, to: stop), !Task.isCancelled,
                  let onward = await Self.leg(from: stop, to: end) else {
                failed.append(station.name)
                continue
            }
            found.append(DetourRanking.Option(station: station, viaKm: there.km + onward.km, viaMinutes: there.minutes + onward.minutes,
                                              directKm: direct.km, directMinutes: direct.minutes))
        }
        guard !Task.isCancelled else { return }
        options = found
        if let kind = selection.kind { notes.append("Vergeleken: \(kind).") }
        if !selection.skipped.isEmpty {
            notes.append("Niet meegenomen, want een andere benzine: \(selection.skipped.joined(separator: ", ")).")
        }
        if found.contains(where: { $0.station.product == "Super 95" }) { notes.append("Super 95 is in Oostenrijk bijna overal E10.") }
        if !failed.isEmpty { notes.append("Geen route gevonden naar: \(failed.joined(separator: ", ")).") }
        if found.count < 2 { message = "Er valt niets te vergelijken: er zijn minder dan twee routes gelukt." }
    }

    /// Alleen getallen verlaten deze functie; de MapKit-objecten blijven hier.
    private static func leg(from: Place, to: Place) async -> (km: Double, minutes: Double)? {
        let request = MKDirections.Request()
        request.source = mapItem(from)
        request.destination = mapItem(to)
        request.transportType = .automobile
        guard let answer = try? await MKDirections(request: request).calculateETA() else { return nil }
        return (answer.distance / 1000, answer.expectedTravelTime / 60)
    }

    private static func mapItem(_ place: Place) -> MKMapItem {
        MKMapItem(location: CLLocation(latitude: place.latitude, longitude: place.longitude), address: nil)
    }

    private static func places(_ query: String) async -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return [] }
        return items.prefix(5).map { item in
            let address = item.address?.fullAddress.replacingOccurrences(of: "\n", with: ", ")
            let name = [item.name, address].compactMap { $0 }.joined(separator: ", ")
            return Place(latitude: item.location.coordinate.latitude, longitude: item.location.coordinate.longitude,
                         address: name.isEmpty ? query : name)
        }
    }

    #if DEBUG
    func loadDemo(_ demo: [DetourRanking.Option]) {
        options = demo
        notes = ["Vergeleken: Euro 95 (E10)."]
    }
    #endif
}
