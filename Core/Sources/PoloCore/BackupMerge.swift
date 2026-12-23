import Foundation

public extension Backup {
    /// Wat er na het terugzetten op het toestel hoort te staan.
    struct Restore: Equatable, Sendable {
        /// De volledige lijsten, nieuwste eerst.
        public var trips: [Trip]
        public var refuels: [Refuel]
        public var car: Car
        public var places: [KnownPlace]
        /// Alleen de routebestanden die nog geschreven moeten worden.
        public var routes: [UUID: String]
        public var newTrips: Int
        public var newRefuels: Int
        public var newPlaces: Int
        /// Ritten en tankbeurten uit de reservekopie die al op het toestel stonden.
        public var alreadyPresent: Int
    }

    /// Voegt samen op id. Wat al op het toestel staat, wordt nooit overschreven.
    func restore(into trips: [Trip], refuels: [Refuel], car: Car, places: [KnownPlace] = [],
                 existingRoutes: Set<UUID>) -> Restore {
        var tripIDs = Set(trips.map(\.id)), refuelIDs = Set(refuels.map(\.id))
        let presentTrips = Set(self.trips.map(\.id)).intersection(tripIDs).count
        let presentRefuels = Set(self.refuels.map(\.id)).intersection(refuelIDs).count
        // Een samengevoegde rit staat in een oudere back-up nog los. Valt een rit helemaal binnen een rit op het toestel,
        // dan is hij er al. Anders tellen die kilometers dubbel.
        func isCovered(_ trip: Trip) -> Bool {
            guard let end = trip.endedAt else { return false }
            return trips.contains { $0.startedAt <= trip.startedAt && end <= $0.endedAt ?? .distantPast }
        }
        let missing = self.trips.filter { !tripIDs.contains($0.id) }
        let covered = Set(missing.filter(isCovered).map(\.id))
        let addedTrips = missing.filter { !covered.contains($0.id) && tripIDs.insert($0.id).inserted }
        let addedRefuels = self.refuels.filter { refuelIDs.insert($0.id).inserted }

        var placeIDs = Set(places.map(\.id))
        let addedPlaces = (self.places ?? []).filter { placeIDs.insert($0.id).inserted }

        var addedRoutes: [UUID: String] = [:]
        for (key, text) in routes.sorted(by: { $0.key < $1.key }) {
            guard let id = UUID(uuidString: key), tripIDs.contains(id), !existingRoutes.contains(id), addedRoutes[id] == nil else { continue }
            addedRoutes[id] = text
        }

        return Restore(trips: (trips + addedTrips).sorted { $0.startedAt > $1.startedAt },
                       refuels: (refuels + addedRefuels).sorted { $0.date > $1.date },
                       car: car == Car() ? self.car ?? car : car,
                       places: places + addedPlaces,
                       routes: addedRoutes,
                       newTrips: addedTrips.count,
                       newRefuels: addedRefuels.count,
                       newPlaces: addedPlaces.count,
                       alreadyPresent: presentTrips + covered.count + presentRefuels)
    }
}
