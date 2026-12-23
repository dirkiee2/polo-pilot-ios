import CoreLocation
import Foundation
import MapKit
import PoloCore

/// Zoekt ontbrekende adressen één voor één op bij Apple. Na een fout is er even rust.
@MainActor
final class AddressBook {
    private var backoff = AddressBackoff()
    private var failed: Set<AddressRules.Target> = []
    private var isRunning = false
    /// Voor tests te vervangen, zodat een antwoord van Apple daar niets verandert.
    var lookup: (Place) async -> String? = { await AddressBook.address(of: $0) }

    func run(_ controller: TripController) async {
        guard !isRunning, backoff.allows(Date()) else { return }
        isRunning = true
        defer { isRunning = false }
        // Elke plek hooguit één keer per ronde, ook als bewaren mislukt.
        var done: Set<AddressRules.Target> = []
        var hasAsked = false
        // Steeds opnieuw bekijken wat ontbreekt: intussen kan de gebruiker zelf iets hebben ingevuld.
        while let next = AddressRules.missing(trips: controller.trips, refuels: controller.refuels, failed: failed)
            .first(where: { !done.contains($0.target) }) {
            done.insert(next.target)
            if let known = AddressRules.known(near: next.place, trips: controller.trips, refuels: controller.refuels) {
                fill(next, with: known, in: controller)
                continue
            }
            if hasAsked { try? await Task.sleep(for: .seconds(1)) }
            hasAsked = true
            guard let found = await lookup(next.place) else {
                failed.insert(next.target)
                backoff.failed(at: Date())
                return
            }
            backoff.succeeded()
            failed.remove(next.target)
            fill(next, with: found, in: controller)
        }
    }

    /// Alleen invullen als de plek nog dezelfde is en nog geen adres heeft.
    private func fill(_ missing: AddressRules.Missing, with address: String, in controller: TripController) {
        var place = missing.place
        place.address = address
        switch missing.target {
        case .tripStart(let id):
            controller.edit(id) { if $0.start == missing.place { $0.start = place } }
        case .tripEnd(let id):
            controller.edit(id) { if $0.end == missing.place { $0.end = place } }
        case .refuel(let id):
            guard var refuel = controller.refuels.first(where: { $0.id == id }), refuel.place == missing.place else { return }
            refuel.place = place
            controller.save(refuel)
        }
    }

    private static func address(of place: Place) async -> String? {
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first else { return nil }
        return item.address?.fullAddress.replacingOccurrences(of: "\n", with: ", ")
    }
}
