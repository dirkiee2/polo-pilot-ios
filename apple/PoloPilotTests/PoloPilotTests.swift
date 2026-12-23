import Foundation
import PoloCore
import SwiftUI
import Testing
import UIKit
@testable import PoloPilot

private func temporaryStore() -> TripStore {
    TripStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
}

@MainActor
private func settings() -> Settings { Settings(defaults: UserDefaults(suiteName: UUID().uuidString)!) }

@MainActor
@Suite(.serialized) struct RitTests {
    @Test func ritOverleeftHerstartEnKomtInDeRegistratie() throws {
        let store = temporaryStore()
        let first = TripController(store: store, settings: settings())
        first.start(TripStart(purpose: .business, odometer: 48_215, rangeKm: 310, stopKm: 235, stopName: "Rustplaats"))
        #expect(first.active?.marginKm == 15)

        let second = TripController(store: store, settings: settings())
        #expect(second.active?.marginKm == 15)
        #expect(second.active?.trip.startOdometer == 48_215)

        second.finish(odometer: 48_300, consumption: 5.9, price: 1.8)
        #expect(second.active == nil)
        let third = TripController(store: store, settings: settings())
        #expect(third.active == nil)
        #expect(third.trips.count == 1)
        #expect(third.trips.first?.distanceKm == 85)
        #expect(third.trips.first?.purpose == .business)
        #expect(third.suggestedOdometer == 48_300)
    }

    @Test func standBijVertrekTeltTankbeurtMee() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        #expect(controller.suggestedOdometer == nil)
        controller.start(TripStart(odometer: 48_000))
        controller.finish(odometer: 48_100, consumption: nil, price: nil)
        #expect(controller.suggestedOdometer == 48_100)
        controller.save(Refuel(date: Date(), liters: 30, odometer: 48_300))
        #expect(controller.suggestedOdometer == 48_300)
    }

    @Test func standOnderwegWerktMetEnZonderBeginstand() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        func drive() {
            // Ruim 500 meter, dus afgerond 1 km.
            let now = Date()
            controller.receive((0...2).map { step in
                GeoSample(time: now.addingTimeInterval(Double(step - 1) * 4), latitude: 50 + Double(step) * 0.0023,
                          longitude: 8, accuracy: 5, speed: 30)
            })
        }
        #expect(controller.estimatedOdometer == nil)
        controller.start(TripStart())
        #expect(controller.estimatedOdometer == nil)
        controller.discard()

        controller.save(Refuel(date: Date().addingTimeInterval(-3600), liters: 30, odometer: 48_000))
        controller.start(TripStart())
        drive()
        #expect(controller.estimatedOdometer == 48_001)
        controller.discard()

        controller.start(TripStart(odometer: 48_215))
        drive()
        #expect(controller.estimatedOdometer == 48_216)
        controller.discard()
    }

    @Test func teHogeSchattingBijVertrekIsTeVerbeteren() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        controller.start(TripStart(odometer: 48_500))
        controller.finish(odometer: 48_450, startOdometer: 48_400, consumption: nil, price: nil)
        #expect(controller.trips.first?.odometerKm == 50)
        #expect(controller.suggestedOdometer == 48_450)
    }

    @Test func ongeldigeInvoerStartGeenRit() {
        #expect(TripStart(purpose: .personal, odometer: "12a", range: "") == nil)
        #expect(TripStart(purpose: .personal, odometer: "", range: "veel") == nil)
        let input = TripStart(purpose: .business, odometer: "48215", range: "310")
        #expect(input?.odometer == 48_215)
        #expect(input?.rangeKm == 310)
        #expect(input?.stopName == nil)
    }

    @Test func pauzeknopWerktViaDeWidget() async throws {
        let controller = TripController(store: temporaryStore(), settings: settings())
        await #expect(throws: BreakIntentError.self) { _ = try await SetBreakIntent(paused: true).perform() }
        controller.start(TripStart())
        _ = try await SetBreakIntent(paused: true).perform()
        #expect(controller.active?.pausedAt != nil)
        _ = try await SetBreakIntent(paused: false).perform()
        #expect(controller.active?.pausedAt == nil)
        #expect(controller.active?.trip.breaks.count == 1)
        controller.discard()
        #expect(controller.trips.isEmpty)
    }

    @Test func gpsTeltKilometersEnVerlaagtBereik() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        controller.start(TripStart(rangeKm: 300))
        let now = Date()
        controller.receive([
            GeoSample(time: now, latitude: 50, longitude: 8, accuracy: 5, speed: 30),
            GeoSample(time: now.addingTimeInterval(4), latitude: 50.0018, longitude: 8, accuracy: 5, speed: 30),
        ])
        #expect((controller.active?.trip.gpsMeters ?? 0) > 190)
        #expect((controller.active?.rangeKm ?? 300) < 299.9)
        controller.discard()
    }

    @Test func routeBlijftBewaardEnVerdwijntMetDeRit() async throws {
        let store = temporaryStore()
        let first = TripController(store: store, settings: settings())
        first.start(TripStart())
        let id = try #require(first.active?.trip.id), now = Date()
        func drive(_ controller: TripController, _ steps: ClosedRange<Int>) {
            for step in steps {
                controller.receive([GeoSample(time: now.addingTimeInterval(Double(step) * 0.5), latitude: 50 + Double(step) * 0.00027,
                                              longitude: 8, accuracy: 5, speed: 30)])
            }
        }
        drive(first, 0...4)
        first.enteredBackground()
        // Herstart halverwege: het tweede stuk komt achter het eerste.
        let second = TripController(store: store, settings: settings())
        drive(second, 5...9)
        second.finish(odometer: nil, consumption: nil, price: nil)
        let route = await second.route(of: id)
        #expect(route.points.count == 3)
        #expect(route.segments.count == 1)
        second.delete(try #require(second.trips.first))
        #expect(await second.route(of: id).points.isEmpty)
    }

    @Test func zonderRouteopnameBlijftErGeenRouteAchter() async throws {
        let controller = TripController(store: temporaryStore(), settings: settings())
        controller.settings.recordsRoute = false
        controller.start(TripStart())
        let id = try #require(controller.active?.trip.id)
        controller.receive([GeoSample(time: Date(), latitude: 50, longitude: 8, accuracy: 5, speed: 30)])
        controller.finish(odometer: nil, consumption: nil, price: nil)
        #expect(await controller.route(of: id).points.isEmpty)
    }

    @Test func tankbeurtBlijftBewaardEnZetHetBereik() throws {
        let store = temporaryStore()
        let first = TripController(store: store, settings: settings())
        first.start(TripStart(rangeKm: 80))
        var refuel = Refuel(date: Date(), liters: 38, total: 70, odometer: 48_000, station: "Aral")
        #expect(first.save(refuel, rangeKm: 620))
        #expect(first.active?.rangeKm == 620)
        first.discard()

        let second = TripController(store: store, settings: settings())
        #expect(second.refuels == [refuel])
        refuel.liters = 39
        second.save(refuel)
        #expect(second.refuels.map(\.liters) == [39])
        second.delete(refuel)
        #expect(TripController(store: store, settings: settings()).refuels.isEmpty)
    }

    @Test func backupBevatRittenTankbeurtenEnRoute() async throws {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        controller.start(TripStart())
        let id = try #require(controller.active?.trip.id), now = Date()
        controller.receive([
            GeoSample(time: now, latitude: 50, longitude: 8, accuracy: 5, speed: 30),
            GeoSample(time: now.addingTimeInterval(4), latitude: 50.0018, longitude: 8, accuracy: 5, speed: 30),
        ])
        controller.finish(odometer: nil, consumption: nil, price: nil)
        controller.save(Refuel(date: now, liters: 38))

        let file = try await controller.backupFile()
        let backup = try Backup.decode(Data(contentsOf: file))
        #expect(backup.trips.count == 1)
        #expect(backup.refuels.count == 1)
        #expect(backup.car == controller.car)
        let route = try String(contentsOf: store.folder.appending(path: "routes/\(id.uuidString).csv"), encoding: .utf8)
        #expect(backup.routes == [id.uuidString: route])
        #expect(Route(text: route).points.count == 2)
    }

    @Test func autoBlijftBewaard() {
        let store = temporaryStore()
        let first = TripController(store: store, settings: settings())
        var car = first.car
        car.plate = "PO-LO-26"
        car.serviceKm = 60_000
        first.save(car)
        let second = TripController(store: store, settings: settings())
        #expect(second.car == car)
        #expect(second.carPhoto == nil)
    }

    @Test func onleesbaarBestandWordtApartGezet() throws {
        let store = temporaryStore()
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data("kapot".utf8).write(to: store.folder.appending(path: "ritten.json"))
        let controller = TripController(store: store, settings: settings())
        #expect(controller.problem != nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: store.folder.path)
        #expect(files.contains { $0.hasPrefix("ritten-onleesbaar-") })
    }

    /// Een afgeronde rit van een half uur met elke minuut een routepunt.
    private func drivenTrip(startingAt start: Date, latitude: Double, in store: TripStore) throws -> Trip {
        var trip = Trip(startedAt: start)
        trip.endedAt = start.addingTimeInterval(1800)
        trip.gpsMeters = 30_000
        let points = (0...30).map { minute in
            RoutePoint(time: start.addingTimeInterval(Double(minute) * 60), latitude: latitude + Double(minute) * 0.009,
                       longitude: 8, speed: 25)
        }
        try store.append(route: points, to: trip.id)
        return trip
    }

    @Test func toegevoegdeRitBlijftBewaardOpVolgorde() throws {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        var later = Trip(startedAt: Date(timeIntervalSince1970: 1_780_000_000))
        later.endedAt = later.startedAt.addingTimeInterval(600)
        later.gpsMeters = 5000
        later.isManual = true
        var earlier = later
        earlier.id = UUID()
        earlier.startedAt = later.startedAt.addingTimeInterval(-86_400)
        earlier.endedAt = earlier.startedAt.addingTimeInterval(600)
        #expect(controller.add(earlier))
        #expect(controller.add(later))
        #expect(TripController(store: store, settings: settings()).trips == [later, earlier])
    }

    @Test func samenvoegenHoudtDeRouteVanBeideRitten() async throws {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let first = try drivenTrip(startingAt: start, latitude: 50, in: store)
        let second = try drivenTrip(startingAt: start.addingTimeInterval(3600), latitude: 50.27, in: store)
        controller.add(first)
        controller.add(second)
        #expect(await controller.merge(second, first))

        let reloaded = TripController(store: store, settings: settings())
        #expect(reloaded.trips.map(\.id) == [first.id])
        #expect(reloaded.trips.first?.endedAt == second.endedAt)
        #expect(reloaded.trips.first?.gpsMeters == 60_000)
        #expect(await reloaded.route(of: first.id).points.count == 62)
        #expect(await reloaded.route(of: second.id).points.isEmpty)
    }

    @Test func splitsenVerdeeltDeRouteOverTweeRitten() async throws {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let trip = try drivenTrip(startingAt: start, latitude: 50, in: store)
        controller.add(trip)
        #expect(await !controller.split(trip, at: start))
        #expect(await controller.split(trip, at: start.addingTimeInterval(900)))

        let reloaded = TripController(store: store, settings: settings())
        #expect(reloaded.trips.count == 2)
        let second = try #require(reloaded.trips.first), first = try #require(reloaded.trips.last)
        #expect(first.id == trip.id && second.id != trip.id)
        #expect(first.gpsMeters + second.gpsMeters == 30_000)
        let firstRoute = await reloaded.route(of: first.id), secondRoute = await reloaded.route(of: second.id)
        #expect(firstRoute.points.count == 15)
        #expect(secondRoute.points.count == 16)
    }

    @Test func instellingWerktDoorInLopendeRit() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        controller.start(TripStart(rangeKm: 300, stopKm: 200))
        controller.settings.reserveKm = 100
        controller.applySettings()
        #expect(controller.active?.marginKm == 0)
        #expect(controller.status?.alert == .stopTooFar)
        controller.discard()
    }
}

@MainActor
@Suite struct WeergaveTests {
    /// Maakt een beeld van het CarPlay-formaat en de widget, om ze op leesbaarheid te kunnen bekijken.
    @Test func maaktVoorbeeld() throws {
        let start = Date(timeIntervalSince1970: 1_798_264_800)
        func status(range: Double, stop: Double?, after: Double, paused: Bool = false) -> TripStatus {
            var active = ActiveTrip(trip: Trip(startedAt: start), plan: TripPlan())
            active.setRange(km: range, at: start)
            active.setStop(km: stop, name: "Rustplaats", at: start)
            if paused { active.pause(at: start + after) }
            return TripStatus(active, at: start + after)
        }
        let states = [status(range: 310, stop: 235, after: 0), status(range: 310, stop: nil, after: 7300),
                      status(range: 310, stop: 260, after: 0), status(range: 55, stop: nil, after: 0),
                      status(range: 310, stop: nil, after: 8000, paused: true)]
        let board = VStack(alignment: .leading, spacing: 12) {
            ForEach(states, id: \.self) { state in
                HStack(spacing: 12) {
                    CompactTripView(status: state).frame(width: 260, height: 84).background(Color.night, in: .rect(cornerRadius: 18))
                    TripWidgetView(snapshot: WidgetSnapshot(status: state)).padding(14).frame(width: 158, height: 158)
                        .background(Color.night, in: .rect(cornerRadius: 24))
                    LockScreenTripView(status: state).frame(width: 370).background(Color.night, in: .rect(cornerRadius: 24))
                }
            }
        }
        .padding(20).background(Color.gray)
        let renderer = ImageRenderer(content: board)
        renderer.scale = 2
        let data = try #require(renderer.uiImage?.pngData())
        Attachment.record(data, named: "polo-pilot-carplay.png")
    }
}

/// Bij `RitTests`, omdat elke nieuwe controller de pauzeknop van de widget overneemt.
extension RitTests {
    /// Een controller met een afgeronde rit met route en een tankbeurt.
    private func filled(in store: TripStore = temporaryStore()) -> TripController {
        let controller = TripController(store: store, settings: settings())
        controller.addresses.lookup = { _ in nil }
        controller.start(TripStart(odometer: 48_000))
        let now = Date()
        controller.receive([
            GeoSample(time: now, latitude: 50, longitude: 8, accuracy: 5, speed: 30),
            GeoSample(time: now.addingTimeInterval(4), latitude: 50.0018, longitude: 8, accuracy: 5, speed: 30),
        ])
        controller.finish(odometer: 48_100, consumption: 5.9, price: 1.8)
        controller.save(Refuel(date: now, liters: 38, total: 70))
        return controller
    }

    private func temporaryFolder() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func terugzettenOpLegeAppGeeftAllesTerugEnMaarEenKeer() async throws {
        let source = temporaryStore()
        let original = filled(in: source)
        let id = try #require(original.trips.first?.id)
        let file = try temporaryFolder().appending(path: "back-up.json")
        try source.backup(trips: original.trips, refuels: original.refuels, car: original.car, at: Date()).encoded().write(to: file)

        let store = temporaryStore()
        let empty = TripController(store: store, settings: settings())
        empty.addresses.lookup = { _ in nil }
        let (backup, plan) = try await empty.inspect(backup: file)
        #expect(plan.newTrips == 1)
        #expect(plan.newRefuels == 1)
        #expect(empty.trips.isEmpty)
        #expect(empty.apply(backup))
        #expect(empty.trips == original.trips)
        #expect(empty.refuels == original.refuels)
        #expect(await empty.route(of: id) == original.route(of: id))
        #expect(TripController(store: store, settings: settings()).trips == original.trips)

        let (_, again) = try await empty.inspect(backup: file)
        #expect(again.newTrips == 0)
        #expect(again.newRefuels == 0)
        #expect(again.alreadyPresent == 2)
        #expect(empty.apply(backup))
        #expect(empty.trips.count == 1)
        #expect(empty.refuels.count == 1)
    }

    @Test func automatischeBackupSchrijftEnOverschrijftNietMetLeeg() async throws {
        let controller = filled()
        let folder = try temporaryFolder()
        await controller.autoBackup.choose(folder)
        #expect(controller.autoBackup.failure == nil)
        #expect(controller.autoBackup.lastSuccess != nil)
        let file = folder.appending(path: BackupFiles.name)
        #expect(try Backup.decode(Data(contentsOf: file)).trips == controller.trips)

        controller.delete(try #require(controller.trips.first))
        await controller.autoBackup.write()
        #expect(controller.autoBackup.failure != nil)
        #expect(try Backup.decode(Data(contentsOf: file)).trips.count == 1)
        controller.autoBackup.stop()
        #expect(!controller.autoBackup.isOn)
    }

    @Test func eenBestaandeBackupBlijftBewaardBijHetKiezenVanDeMap() async throws {
        let folder = try temporaryFolder()
        let first = filled()
        await first.autoBackup.choose(folder)
        let second = filled()
        await second.autoBackup.choose(folder)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.hasPrefix("PoloPilot-back-up-eerder-") })
        #expect(names.contains(BackupFiles.previousName))
    }

    @Test func logboekBevatGeenPlaatsenOfStanden() throws {
        let controller = filled()
        controller.logbook.flush()
        let text = try String(contentsOf: controller.logbook.file, encoding: .utf8)
        #expect(text.contains("rit gestart"))
        #expect(text.contains("rit afgerond"))
        for secret in ["50.0018", "50,0018", "48000", "48.000", "48100"] {
            #expect(!text.contains(secret))
        }
    }

    @Test func logboekBlijftKlein() throws {
        var logbook = Logbook(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
        logbook.maxBytes = 1000
        for number in 0..<100 { logbook.log("regel", code: number) }
        logbook.flush()
        let text = try String(contentsOf: logbook.file, encoding: .utf8)
        #expect(text.utf8.count <= 1000)
        #expect(text.hasSuffix("regel (99)\n"))
        #expect(!text.contains("regel (0)"))
    }
}

/// Bij `RitTests`, omdat elke nieuwe controller de opdrachten overneemt.
extension RitTests {
    @Test func opdrachtenStartenHervattenEnRondenAf() async throws {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        controller.save(Refuel(date: Date().addingTimeInterval(-3600), liters: 30, odometer: 48_000))

        _ = try await StartTripIntent().perform()
        #expect(controller.active?.trip.needsReview == true)
        #expect(controller.active?.trip.startOdometer == 48_000)
        #expect(controller.settings.lastStartShortcut != nil)
        let id = controller.active?.trip.id

        _ = try await LeaveCarIntent().perform()
        #expect(controller.active?.pausedAt != nil)
        #expect(controller.active?.finishesWhenParked == true)
        #expect(controller.settings.lastLeaveShortcut != nil)

        _ = try await StartTripIntent().perform()
        #expect(controller.active?.trip.id == id)
        #expect(controller.active?.pausedAt == nil)
        #expect(controller.active?.finishesWhenParked == false)
        #expect(controller.startAutomatically() == .alreadyRunning)

        _ = try await FinishTripIntent().perform()
        #expect(controller.active == nil)
        #expect(controller.trips.first?.needsReview == true)
        #expect(controller.trips.first?.endOdometer == nil)
        #expect(TripController(store: store, settings: settings()).trips.count == 1)
    }

    @Test func eigenPauzeBlijftStaanBijStartOpdracht() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        controller.start(TripStart())
        controller.setBreak(true)
        #expect(controller.startAutomatically() == .alreadyRunning)
        #expect(controller.active?.pausedAt != nil)
        #expect(controller.active?.trip.needsReview == false)
        controller.discard()
    }

    @Test func naDertigMinutenStilstandIsDeRitBijHetLadenAfgerond() throws {
        let store = temporaryStore()
        let left = Date().addingTimeInterval(-40 * 60)
        var parked = ActiveTrip(trip: Trip(startedAt: left.addingTimeInterval(-3600)), plan: TripPlan())
        parked.leaveCar(at: left)
        try store.save(active: parked)

        let controller = TripController(store: store, settings: settings())
        #expect(controller.active == nil)
        #expect(controller.trips.map(\.id) == [parked.trip.id])
        #expect(controller.trips.first?.endedAt == left)
        #expect(controller.trips.first?.needsReview == true)
        #expect(try store.loadActive() == nil)
    }

    @Test func startNaLangStilstaanBegintEenNieuweRit() throws {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        var parked = ActiveTrip(trip: Trip(startedAt: Date().addingTimeInterval(-7200)), plan: TripPlan())
        parked.leaveCar(at: Date().addingTimeInterval(-3600))
        try store.save(active: parked)
        let second = TripController(store: store, settings: controller.settings)
        #expect(second.startAutomatically() == .started)
        #expect(second.active?.trip.id != parked.trip.id)
        #expect(second.trips.count == 1)
        second.discard()
    }
}

extension RitTests {
    /// Verzonnen plekken, zo'n 11 km uit elkaar.
    private var home: KnownPlace { KnownPlace(id: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!, name: "Thuis", latitude: 52, longitude: 5, kind: .home) }
    private var work: KnownPlace { KnownPlace(id: UUID(uuidString: "00000000-0000-0000-0000-000000000012")!, name: "Werk", latitude: 52.1, longitude: 5, kind: .work) }

    @Test func vastePlekkenBlijvenBewaard() {
        let store = temporaryStore()
        let first = TripController(store: store, settings: settings())
        var place = home
        #expect(first.save(place))
        place.radius = 250
        #expect(first.save(place))
        let second = TripController(store: store, settings: settings())
        #expect(second.places == [place])
        second.delete(place)
        #expect(TripController(store: store, settings: settings()).places.isEmpty)
    }

    @Test func backupNeemtVastePlekkenMee() async throws {
        let source = TripController(store: temporaryStore(), settings: settings())
        source.save(home)
        let file = try await source.backupFile()

        let store = temporaryStore()
        let target = TripController(store: store, settings: settings())
        target.save(work)
        let (backup, plan) = try await target.inspect(backup: file)
        #expect(backup.places == [home])
        #expect(plan.newPlaces == 1)
        #expect(target.apply(backup))
        #expect(TripController(store: store, settings: settings()).places == [work, home])
        let (_, again) = try await target.inspect(backup: file)
        #expect(again.newPlaces == 0)
    }

    /// Een rit van thuis die bij het werk is aangekomen en nog loopt.
    private func arrivedAtWork(automatically: Bool, in store: TripStore) throws {
        let now = Date()
        var trip = Trip(startedAt: now.addingTimeInterval(-1800))
        trip.start = home.place
        trip.needsReview = automatically
        var active = ActiveTrip(trip: trip, plan: TripPlan())
        _ = active.receive([GeoSample(time: now.addingTimeInterval(-2), latitude: 52.1, longitude: 5, accuracy: 5, speed: 0)], now: now)
        try store.save(active: active)
    }

    @Test func automatischeRitKrijgtEenVoorstelEnNakijkenZetDeVlagUit() throws {
        let store = temporaryStore()
        TripController(store: store, settings: settings()).save(home)
        TripController(store: store, settings: settings()).save(work)
        try arrivedAtWork(automatically: true, in: store)
        let controller = TripController(store: store, settings: settings())
        let trip = try #require(controller.finishAutomatically())
        #expect(controller.trips.first?.purpose == .business)
        #expect(controller.trips.first?.needsReview == true)

        controller.edit(trip.id) {
            $0.purpose = .personal
            $0.needsReview = false
        }
        let saved = TripController(store: store, settings: settings()).trips.first
        #expect(saved?.purpose == .personal)
        #expect(saved?.needsReview == false)
    }

    @Test func zelfGestarteRitHoudtDeGekozenSoort() throws {
        let store = temporaryStore()
        TripController(store: store, settings: settings()).save(home)
        TripController(store: store, settings: settings()).save(work)
        try arrivedAtWork(automatically: false, in: store)
        let controller = TripController(store: store, settings: settings())
        _ = controller.finishAutomatically()
        #expect(controller.trips.first?.purpose == .personal)
    }
}
