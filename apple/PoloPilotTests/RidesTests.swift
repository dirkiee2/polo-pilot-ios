import Foundation
import PoloCore
import Testing
@testable import PoloPilot

private func rideStore() -> TripStore {
    TripStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
}

@MainActor
private func rideSettings() -> Settings { Settings(defaults: UserDefaults(suiteName: UUID().uuidString)!) }

/// Bij `RitTests`, omdat elke nieuwe controller de opdrachten en de pauzeknop overneemt.
extension RitTests {
    /// Een rit die tien uur geleden begon en acht uur geleden op de parkeerplaats eindigde.
    private func forgotten(automatically: Bool, arrival: Date) -> ActiveTrip {
        let start = arrival.addingTimeInterval(-7200)
        var trip = Trip(purpose: .business, startedAt: start)
        trip.needsReview = automatically
        var active = ActiveTrip(trip: trip, plan: TripPlan())
        _ = active.receive([GeoSample(time: start, latitude: 50, longitude: 8, accuracy: 5, speed: 3),
                            GeoSample(time: arrival, latitude: 50.3, longitude: 8, accuracy: 5, speed: 3)], now: arrival)
        return active
    }

    private func fuelledCar() -> Car {
        var car = Car()
        (car.plate, car.factoryPlate, car.factoryConsumption) = ("PO-LO-26", "POLO26", 5)
        return car
    }

    @Test(arguments: [false, true]) func vergetenRitSluitEnDeVolgendeBegintGewoon(automatically: Bool) throws {
        let store = rideStore()
        let arrival = Date().addingTimeInterval(-8 * 3600)
        let old = forgotten(automatically: automatically, arrival: arrival)
        try store.save(active: old)

        let controller = TripController(store: store, settings: rideSettings())
        #expect(controller.active == nil)
        #expect(controller.trips.map(\.id) == [old.trip.id])
        #expect(controller.trips.first?.endedAt == arrival)
        #expect(controller.trips.first?.needsReview == true)
        #expect(controller.trips.first?.purpose == .business)
        #expect(controller.trips.first?.endMissing == nil)
        #expect(controller.startAutomatically() == .started)
        #expect(controller.active?.trip.id != old.trip.id)
        controller.discard()
    }

    @Test func automatischeStartBewaartGeenStandEnKrijgtEenBereik() {
        let controller = TripController(store: rideStore(), settings: rideSettings())
        controller.save(fuelledCar())
        controller.save(Refuel(date: Date().addingTimeInterval(-3600), liters: 30, odometer: 48_000))
        #expect(controller.startAutomatically() == .started)
        #expect(controller.active?.trip.startOdometer == nil)
        #expect(controller.active?.rangeKm == 800)
        #expect(controller.active?.rangeIsEstimate == true)
        controller.discard()

        // Zelf starten met een leeg veld geeft dezelfde schatting, een ingevulde actieradius gaat voor.
        controller.start(TripStart())
        #expect(controller.active?.rangeKm == 800)
        controller.update(rangeKm: 300, stopKm: nil, stopName: nil)
        #expect(controller.active?.rangeIsEstimate == false)
        // Tanken zonder actieradius: opnieuw geschat.
        controller.save(Refuel(date: Date(), liters: 20))
        #expect(controller.active?.rangeIsEstimate == true)
        #expect((controller.active?.rangeKm ?? 0) > 790)
        controller.discard()
    }

    @Test func standUitVolkswagenWordtNaEenAutomatischeRitOvergenomen() {
        let controller = TripController(store: rideStore(), settings: rideSettings())
        controller.save(Refuel(date: Date().addingTimeInterval(-3600), liters: 30, odometer: 48_000))
        controller.startAutomatically()
        controller.finishAutomatically()
        #expect(controller.trips.first?.startOdometer == nil)
        #expect(controller.adoptOdometer(48_001, at: Date()) == .adopted)
        #expect(controller.car.odometerReading == 48_001)
    }

    @Test func dashboardstandBlijftBewaard() {
        let store = rideStore()
        let first = TripController(store: store, settings: rideSettings())
        first.save(fuelledCar())
        #expect(first.saveDashboard(odometer: 48_000, rangeKm: 420))
        // Alleen een stand laat de actieradius staan, ook als die stand lager is.
        #expect(first.saveDashboard(odometer: 47_990, rangeKm: nil))

        let second = TripController(store: store, settings: rideSettings())
        #expect(second.car.odometerReading == 47_990)
        #expect(second.car.portalRangeKm == 420)
        #expect(second.car.portalFuelPercent == nil)
        #expect(second.car.fuelFromDashboard == true)
        #expect(second.suggestedOdometer == 47_990)
        #expect(second.fuelEstimate?.rangeKm == 420)
        #expect(second.fuelEstimate?.source == .dashboard)

        second.start(TripStart())
        #expect(second.saveDashboard(odometer: nil, rangeKm: 380))
        #expect(second.active?.rangeKm == 380)
        #expect(second.active?.rangeIsEstimate == false)
        second.discard()
    }

    /// Letterlijk de vorm van build 3, zonder de velden van later.
    @Test func oudeAutoEnLopendeRitBlijvenLeesbaar() throws {
        let store = rideStore()
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let car = #"{"name":"Testauto","tankLiters":45,"hasRecall":true,"plate":"PO-LO-26","serviceKm":30000}"#
        let active = #"{"pausedAt":801693400,"legStartedAt":801692800,"lowRangeReported":false,"plan":{"breakMinutes":120,"reserveKm":60},"parkedReported":false,"breakReminders":0,"trip":{"gpsMeters":300,"startedAt":801692800,"id":"00000000-0000-0000-0000-000000000004","startOdometer":1080,"purpose":"personal","hasGap":false,"breaks":[],"note":""}}"#
        try Data(car.utf8).write(to: store.folder.appending(path: "auto.json"))
        try Data(active.utf8).write(to: store.folder.appending(path: "lopend.json"))
        #expect(try store.loadActive()?.trip.startOdometer == 1080)

        let controller = TripController(store: store, settings: rideSettings())
        #expect(controller.problem == nil)
        #expect(controller.car.plate == "PO-LO-26")
        #expect(controller.car.fuelFromDashboard == nil)
        // Zo'n oude rit is allang vergeten en wordt bewaard.
        #expect(controller.active == nil)
        #expect(controller.trips.first?.startOdometer == 1080)
        #expect(controller.trips.first?.endedAt == Date(timeIntervalSinceReferenceDate: 801_693_400))
    }
}
