import Foundation

public extension Backup {
    /// Wat er na het terugzetten op het toestel hoort te staan.
    struct Restore: Equatable, Sendable {
        /// De volledige lijsten, nieuwste eerst.
        public var trips: [Trip]
        public var refuels: [Refuel]
        public var car: Car
        public var places: [KnownPlace]
        public var journeys: [Journey]
        /// Alleen de routebestanden die nog geschreven moeten worden.
        public var routes: [UUID: String]
        public var newTrips: Int
        public var newRefuels: Int
        public var newPlaces: Int
        public var newJourneys: Int
        /// Ritten en tankbeurten uit de reservekopie die al op het toestel stonden.
        public var alreadyPresent: Int
    }

    /// Voegt samen op id. Wat al op het toestel staat, wordt nooit overschreven.
    func restore(into trips: [Trip], refuels: [Refuel], car: Car, places: [KnownPlace] = [], journeys: [Journey] = [],
                 existingRoutes: Set<UUID>) -> Restore {
        var tripIDs = Set(trips.map(\.id)), refuelIDs = Set(refuels.map(\.id))
        let presentTrips = Set(self.trips.map(\.id)).intersection(tripIDs).count
        let presentRefuels = Set(self.refuels.map(\.id)).intersection(refuelIDs).count
        // Een samengevoegde rit staat in een oudere back-up nog los. Valt een rit helemaal binnen een rit op het toestel,
        // dan is hij er al. Anders tellen die kilometers dubbel.
        func cover(_ trip: Trip) -> UUID? {
            guard let end = trip.endedAt else { return nil }
            return trips.first { $0.startedAt <= trip.startedAt && end <= $0.endedAt ?? .distantPast }?.id
        }
        let missing = self.trips.filter { !tripIDs.contains($0.id) }
        let coveredBy = Dictionary(missing.compactMap { trip in cover(trip).map { (trip.id, $0) } }, uniquingKeysWith: { first, _ in first })
        let covered = Set(coveredBy.keys)
        let addedTrips = missing.filter { !covered.contains($0.id) && tripIDs.insert($0.id).inserted }
        let addedRefuels = self.refuels.filter { refuelIDs.insert($0.id).inserted }

        var placeIDs = Set(places.map(\.id))
        let addedPlaces = (self.places ?? []).filter { placeIDs.insert($0.id).inserted }

        var journeyIDs = Set(journeys.map(\.id))
        let addedJourneys = (self.journeys ?? []).filter { journeyIDs.insert($0.id).inserted }.map { journey in
            // Een rit die intussen is samengevoegd, telt mee als de rit waar hij nu in zit.
            var journey = journey
            for (old, new) in coveredBy { journey.include(new, ifContains: [old]) }
            return journey
        }

        var addedRoutes: [UUID: String] = [:]
        for (key, text) in routes.sorted(by: { $0.key < $1.key }) {
            guard let id = UUID(uuidString: key), tripIDs.contains(id), !existingRoutes.contains(id), addedRoutes[id] == nil else { continue }
            addedRoutes[id] = text
        }

        return Restore(trips: (trips + addedTrips).sorted { $0.startedAt > $1.startedAt },
                       refuels: (refuels + addedRefuels).sorted { $0.date > $1.date },
                       car: self.car.map { car.filled(from: $0) } ?? car,
                       places: places + addedPlaces,
                       journeys: journeys + addedJourneys,
                       routes: addedRoutes,
                       newTrips: addedTrips.count,
                       newRefuels: addedRefuels.count,
                       newPlaces: addedPlaces.count,
                       newJourneys: addedJourneys.count,
                       alreadyPresent: presentTrips + covered.count + presentRefuels)
    }
}

extension Car {
    /// Vult elk veld dat nog de beginwaarde heeft aan uit de back-up. Wat je zelf invulde, blijft.
    /// Zet elk nieuw veld van `Car` ook hier.
    func filled(from backup: Car) -> Car {
        // Een back-up van een andere auto vult deze niet aan.
        let own = LicensePlate.normalized(plate), other = LicensePlate.normalized(backup.plate)
        guard own.isEmpty || other.isEmpty || own == other else { return self }
        let empty = Car()
        var result = self
        func fill<Value: Equatable>(_ path: WritableKeyPath<Car, Value>) {
            if result[keyPath: path] == empty[keyPath: path] { result[keyPath: path] = backup[keyPath: path] }
        }
        fill(\.name)
        fill(\.plate)
        fill(\.tankLiters)
        fill(\.inspectionDue)
        fill(\.hasRecall)
        fill(\.serviceKm)
        fill(\.serviceDate)
        fill(\.brand)
        fill(\.model)
        fill(\.availableFrom)
        fill(\.availableUntil)
        fill(\.kmRate)
        fill(\.isCompanyCar)
        fill(\.tracksPersonalLimit)
        fill(\.hasFuelCard)
        // Het verbruik hoort bij het kenteken waarvoor het is opgehaald.
        if factoryConsumption == nil {
            result.factoryConsumption = backup.factoryConsumption
            result.factoryPlate = backup.factoryPlate
        }
        // Een meting hoort bij zijn moment: als groep overnemen, de nieuwste wint.
        if (backup.odometerReadAt ?? .distantPast) > (odometerReadAt ?? .distantPast) {
            result.odometerReading = backup.odometerReading
            result.odometerReadAt = backup.odometerReadAt
        }
        if (backup.portalFuelReadAt ?? .distantPast) > (portalFuelReadAt ?? .distantPast) {
            result.portalFuelPercent = backup.portalFuelPercent
            result.portalRangeKm = backup.portalRangeKm
            result.portalFuelReadAt = backup.portalFuelReadAt
            result.fuelFromDashboard = backup.fuelFromDashboard
        }
        return result
    }
}
