import Foundation
import PoloCore
import Testing
@testable import PoloPilot

private func emptyStore() -> TripStore {
    TripStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
}

@MainActor
private func controller(_ store: TripStore, settings: Settings? = nil) -> TripController {
    let controller = TripController(store: store, settings: settings ?? Settings(defaults: UserDefaults(suiteName: UUID().uuidString)!))
    controller.addresses.lookup = { _ in nil }
    return controller
}

private let start = Date(timeIntervalSince1970: 1_780_000_000)

private func drive(after seconds: TimeInterval, km: Double, _ purpose: TripPurpose = .personal) -> Trip {
    var trip = Trip(purpose: purpose, startedAt: start.addingTimeInterval(seconds))
    trip.endedAt = trip.startedAt.addingTimeInterval(600)
    trip.gpsMeters = km * 1000
    return trip
}

private func route(for trip: Trip, in store: TripStore) throws {
    try store.append(route: [RoutePoint(time: trip.startedAt, latitude: 50, longitude: 8, speed: 20),
                             RoutePoint(time: trip.startedAt.addingTimeInterval(60), latitude: 50.01, longitude: 8, speed: 20)],
                     to: trip.id)
}

@MainActor
@Suite struct AanpassenTests {
    @Test func prullenbakOverleeftHerstartEnZetTerugMetRoute() async throws {
        let store = emptyStore()
        let first = controller(store)
        let trip = drive(after: 0, km: 5)
        try route(for: trip, in: store)
        first.add(trip)
        first.delete(trip)
        #expect(first.trips.isEmpty)

        let second = controller(store)
        #expect(second.trips.isEmpty)
        #expect(second.deletedTrips.map(\.trip) == [trip])
        #expect(second.restoreDeleted(trip.id))
        let third = controller(store)
        #expect(third.trips == [trip] && third.deletedTrips.isEmpty)
        #expect(await third.route(of: trip.id).points.count == 2)
    }

    @Test func naDertigDagenVerdwijntDeRitMetRoute() async throws {
        let store = emptyStore()
        let trip = drive(after: 0, km: 5)
        try route(for: trip, in: store)
        try store.save(deleted: [DeletedTrip(trip: trip, deletedAt: Date().addingTimeInterval(-29 * 86_400))])
        #expect(controller(store).deletedTrips.count == 1)

        try store.save(deleted: [DeletedTrip(trip: trip, deletedAt: Date().addingTimeInterval(-31 * 86_400))])
        let app = controller(store)
        #expect(app.deletedTrips.isEmpty)
        #expect(await app.route(of: trip.id).points.isEmpty)
        #expect(try store.loadDeleted().isEmpty)
    }

    @Test func ritUitDeBackupStaatNietDubbelNaTerugzetten() throws {
        let app = controller(emptyStore())
        let trip = drive(after: 0, km: 5)
        app.add(trip)
        app.delete(trip)
        let backup = Backup(createdAt: start, trips: [trip], refuels: [], car: nil, routes: [:], photo: nil)
        #expect(app.apply(backup))
        #expect(app.trips == [trip] && app.deletedTrips.isEmpty)
        #expect(!app.restoreDeleted(trip.id))
        #expect(app.trips.count == 1)
    }

    @Test func meldingOverPriveKomtNaEenCorrectieOpnieuw() {
        let app = controller(emptyStore())
        var sent: [String] = []
        app.notifyLimit = { title, _, _ in sent.append(title) }
        var car = Car()
        car.isCompanyCar = true
        car.tracksPersonalLimit = true
        app.save(car)
        var trip = Trip(startedAt: Date())
        trip.endedAt = trip.startedAt.addingTimeInterval(600)
        trip.gpsMeters = 600_000
        app.add(trip)
        #expect(sent.count == 1)
        app.delete(trip)
        app.restoreDeleted(trip.id)
        #expect(sent == ["Boven je grens voor privé", "Boven je grens voor privé"])
    }

    @Test func samenvoegenMetGekozenSoort() async {
        let store = emptyStore()
        let app = controller(store)
        let first = drive(after: 0, km: 30), second = drive(after: 700, km: 2, .business)
        app.add(first)
        app.add(second)
        #expect(await app.merge(first, second, purpose: .business))
        #expect(controller(store).trips.map(\.purpose) == [.business])
    }

    @Test func tijdenAanpassenBlijftBewaardEnOpVolgorde() {
        let store = emptyStore()
        let app = controller(store)
        let first = drive(after: 0, km: 1), second = drive(after: 3600, km: 2)
        app.add(first)
        app.add(second)
        #expect(!app.setTimes(first.id, start: start, end: start))
        #expect(app.setTimes(first.id, start: start.addingTimeInterval(7200), end: start.addingTimeInterval(7800)))
        let trips = controller(store).trips
        #expect(trips.map(\.id) == [first.id, second.id])
        #expect(trips.first?.startedAt == start.addingTimeInterval(7200))
        #expect(trips.first?.gpsMeters == 1000)
    }
}
