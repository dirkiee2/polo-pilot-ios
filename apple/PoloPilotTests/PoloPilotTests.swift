import Foundation
import PDFKit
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
        // De route blijft zolang de rit in de prullenbak staat.
        #expect(await second.route(of: id).points.count == 3)
        second.emptyDeleted()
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
    fileprivate func drivenTrip(startingAt start: Date, latitude: Double, in store: TripStore) throws -> Trip {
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
                    CompactTripView(status: state).frame(width: 260, height: 84).background(Color.nightDark, in: .rect(cornerRadius: 18))
                    TripWidgetView(snapshot: WidgetSnapshot(status: state)).padding(14).frame(width: 158, height: 158)
                        .background(Color.nightDark, in: .rect(cornerRadius: 24))
                    LockScreenTripView(status: state).frame(width: 370).background(Color.nightDark, in: .rect(cornerRadius: 24))
                }
            }
        }
        .padding(20).background(Color.gray)
        let renderer = ImageRenderer(content: board)
        renderer.scale = 2
        let data = try #require(renderer.uiImage?.pngData())
        Attachment.record(data, named: "polo-pilot-carplay.png")
    }

    /// Ook zonder gegevens moet elke weergave van de auto-widget iets tonen.
    @Test(arguments: [ColorScheme.dark, .light]) func autoWidgetZonderGegevens(scheme: ColorScheme) throws {
        let empty = WidgetSnapshot(), now = Date()
        let board = VStack(spacing: 12) {
            CarMediumView(snapshot: empty, now: now).padding(16).frame(width: 338, height: 158)
            CarLargeView(snapshot: empty, now: now).padding(16).frame(width: 338, height: 354)
            CarCircularView(snapshot: empty).frame(width: 72, height: 72)
            CarRectangularView(snapshot: empty, now: now).frame(width: 160, height: 72)
            CarInlineView(snapshot: empty)
        }
        .padding().background(Color.night).environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: board)
        renderer.scale = 2
        let data = try #require(renderer.uiImage?.pngData())
        Attachment.record(data, named: "polo-pilot-widgets-leeg-\(scheme == .dark ? "donker" : "licht").png")
    }
}

@MainActor
@Suite struct ThemaTests {
    @Test func themaIsStandaardDonkerEnBlijftBewaard() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let first = Settings(defaults: defaults)
        #expect(first.theme == .dark)
        #expect(first.theme.colorScheme == .dark)
        first.theme = .light
        #expect(Settings(defaults: defaults).theme == .light)
        first.theme = .system
        #expect(Settings(defaults: defaults).theme.colorScheme == nil)
        defaults.set("paars", forKey: "theme")
        #expect(Settings(defaults: defaults).theme == .dark)
    }
}

@MainActor
@Suite struct WidgetGegevensTests {
    @Test func oudeStandBlijftLeesbaar() throws {
        let old = Data(#"{"last":{"km":42,"endedAt":0}}"#.utf8)
        let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: old)
        #expect(snapshot.last?.km == 42)
        #expect(snapshot.car == nil)
        #expect(snapshot.theme == nil)
    }
}

/// Bij `RitTests`, omdat elke nieuwe controller de pauzeknop van de widget overneemt.
extension RitTests {
    @Test func widgetKrijgtAutogegevensZonderKentekenOfAdres() throws {
        let controller = TripController(store: temporaryStore(), settings: settings())
        var car = Car()
        car.plate = "PO-LO-26"
        controller.save(car)
        controller.start(TripStart(odometer: 48_000))
        controller.finish(odometer: 48_100, consumption: nil, price: nil)
        controller.settings.theme = .light
        let snapshot = controller.widgetSnapshot(WidgetSnapshot())
        #expect(snapshot.car?.odometer == 48_100)
        #expect(snapshot.car?.monthKm == 100)
        #expect(snapshot.car?.rangeKm == nil)
        #expect(snapshot.theme == "light")
        let text = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        #expect(!text.contains("PO-LO"))
    }

    @Test func knoppenInHetBedieningspaneelOpenenHetJuisteScherm() async throws {
        let controller = TripController(store: temporaryStore(), settings: settings())
        _ = try await RefuelControlIntent().perform()
        #expect(controller.showsRefuel)
        _ = try await StartTripControlIntent().perform()
        #expect(controller.active != nil)
        #expect(controller.showsTrip)
        controller.discard()
    }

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
        // Een schatting komt nooit als echte stand in de rit.
        #expect(controller.active?.trip.startOdometer == nil)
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

extension RitTests {
    @Test func garageBlijftBewaardEnRuimtBijlagenOp() throws {
        let store = temporaryStore()
        let date = Date(timeIntervalSince1970: 1_900_000_000)
        try store.save(garage: GarageData(expenses: [Expense(amount: 10, date: date)]))
        let first = TripController(store: store, settings: settings())
        var entry = MaintenanceEntry(date: date, cost: 100, attachments: ["a.pdf"])
        #expect(first.garage.save(entry, adding: [PendingAttachment(data: Data([1, 2]), fileName: "a.pdf")]))

        let second = TripController(store: store, settings: settings())
        #expect(second.garage.data.entries == [entry])
        #expect(second.garage.data.expenses.count == 1)
        #expect((try? Data(contentsOf: second.garage.url(of: "a.pdf"))) == Data([1, 2]))

        entry.attachments = []
        #expect(second.garage.save(entry))
        #expect(!FileManager.default.fileExists(atPath: second.garage.url(of: "a.pdf").path))
    }

    @Test func backupNeemtGarageEnBijlageMee() async throws {
        let sourceStore = temporaryStore()
        var glovebox = Glovebox()
        glovebox.oil = "5W-30"
        glovebox.documents = [Glovebox.Document(name: "Polis", fileName: "polis.pdf")]
        try sourceStore.save(garage: GarageData(glovebox: glovebox))
        try sourceStore.save(document: Data([7, 8, 9]), name: "polis.pdf")
        let source = TripController(store: sourceStore, settings: settings())
        let file = try await source.backupFile()

        let store = temporaryStore()
        try store.save(garage: GarageData(expenses: [Expense(amount: 5, date: Date())]))
        let target = TripController(store: store, settings: settings())
        let (backup, _) = try await target.inspect(backup: file)
        #expect(target.garage.newItems(in: backup) == 1)
        #expect(target.apply(backup))
        let restored = TripController(store: store, settings: settings()).garage
        #expect(restored.data.expenses.count == 1)
        #expect(restored.data.glovebox.oil == "5W-30")
        #expect(restored.data.glovebox.documents.map(\.name) == ["Polis"])
        #expect((try? Data(contentsOf: restored.url(of: "polis.pdf"))) == Data([7, 8, 9]))
        #expect(target.garage.newItems(in: backup) == 0)
    }

    /// Reizen, uitgaven en het handschoenenkastje zijn niet meer te zien, maar mogen nooit verdwijnen.
    @Test func eerderIngevuldeGegevensBlijvenNaOpslaanEnTerugzetten() async throws {
        let store = temporaryStore()
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let journeys = #"[{"id":"00000000-0000-0000-0000-000000000021","name":"Proefreis","tripIDs":["00000000-0000-0000-0000-000000000022"],"addedCosts":["00000000-0000-0000-0000-000000000023"],"excludedCosts":["00000000-0000-0000-0000-000000000024"]}]"#
        let garage = #"{"entries":[],"expenses":[{"id":"00000000-0000-0000-0000-000000000023","name":"Vignet","kind":"vignette","amount":12.4,"date":800000000,"repeats":"yearly","endDate":900000000}],"glovebox":{"frontNormal":2.3,"rearNormal":2.1,"frontLoaded":2.5,"rearLoaded":2.9,"oil":"5W-30","tireSize":"185/65 R15","assistanceName":"Voorbeeld Wegenhulp","assistancePhone":"0800 0000","insurer":"Voorbeeld","policyNumber":"VB-000000","documents":[{"id":"00000000-0000-0000-0000-000000000025","name":"Polis","fileName":"polis.pdf"}]}}"#
        try Data(journeys.utf8).write(to: store.folder.appending(path: "reizen.json"))
        try Data(garage.utf8).write(to: store.folder.appending(path: "garage.json"))
        try store.save(document: Data([4, 5]), name: "polis.pdf")
        let expectedJourneys = try JSONDecoder().decode([Journey].self, from: Data(journeys.utf8))
        let expected = try JSONDecoder().decode(GarageData.self, from: Data(garage.utf8))

        let controller = TripController(store: store, settings: settings())
        #expect(controller.journeys == expectedJourneys)
        #expect(controller.garage.data == expected)
        // Een nieuwe beurt schrijft garage.json opnieuw.
        let entry = MaintenanceEntry(date: Date(timeIntervalSince1970: 1_780_000_000))
        #expect(controller.garage.save(entry))
        let reloaded = TripController(store: store, settings: settings())
        #expect(reloaded.garage.data.expenses == expected.expenses)
        #expect(reloaded.garage.data.glovebox == expected.glovebox)

        let file = try await reloaded.backupFile()
        let emptyStore = temporaryStore()
        let target = TripController(store: emptyStore, settings: settings())
        let (backup, _) = try await target.inspect(backup: file)
        #expect(target.apply(backup))
        let restored = TripController(store: emptyStore, settings: settings())
        #expect(restored.journeys == expectedJourneys)
        #expect(restored.garage.data.expenses == expected.expenses)
        #expect(restored.garage.data.glovebox == expected.glovebox)
        #expect(restored.garage.data.entries == [entry])
        #expect((try? Data(contentsOf: restored.garage.url(of: "polis.pdf"))) == Data([4, 5]))
    }

    @Test func bijlageUitBackupBlijftBinnenDeMap() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        var glovebox = Glovebox()
        glovebox.documents = [Glovebox.Document(name: "Raar", fileName: "../garage.json")]
        let backup = Backup(createdAt: Date(), trips: [], refuels: [], car: nil, routes: [:], photo: nil,
                            garage: GarageData(glovebox: glovebox), documents: ["../garage.json": Data([0])])
        #expect(controller.apply(backup))
        #expect(TripController(store: controller.garage.store, settings: settings()).garage.data.glovebox.documents.count == 1)
    }

    @Test func kilometermeldingKomtMaarEenKeer() {
        let own = settings()
        var car = Car()
        car.serviceKm = 50_000
        let now = Date()
        let first = GarageNotifications.plan(car: car, odometer: 49_000, settings: own, now: now)
        #expect(first.map(\.id) == [GarageReminders.kmReminderID])
        // Nog niet afgegaan: hetzelfde moment blijft staan.
        #expect(GarageNotifications.plan(car: car, odometer: 49_100, settings: own, now: now).first?.date == first.first?.date)
        let later = now.addingTimeInterval(3 * 86_400)
        #expect(GarageNotifications.plan(car: car, odometer: 49_200, settings: own, now: later).isEmpty)
        car.serviceKm = 50_500
        #expect(GarageNotifications.plan(car: car, odometer: 49_200, settings: own, now: later).count == 1)
    }
}

@MainActor
@Suite(.serialized) struct LeaseAutoTests {
    private func companyCar() -> Car {
        var car = Car()
        (car.isCompanyCar, car.tracksPersonalLimit, car.hasFuelCard) = (true, true, true)
        return car
    }

    private func drive(_ km: Double) -> Trip {
        var trip = Trip(startedAt: Date())
        trip.endedAt = trip.startedAt
        trip.gpsMeters = km * 1000
        return trip
    }

    @Test func oudeAutoBlijftLeesbaar() throws {
        let store = temporaryStore()
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data(#"{"name":"Mijn Polo","plate":"PO-LO-26","tankLiters":40,"hasRecall":false}"#.utf8)
            .write(to: store.folder.appending(path: "auto.json"))
        let controller = TripController(store: store, settings: settings())
        #expect(controller.problem == nil)
        #expect(controller.car.plate == "PO-LO-26")
        #expect(!controller.car.isCompanyCar && !controller.car.tracksPersonalLimit && !controller.car.hasFuelCard)
        #expect(controller.personalUse == nil)
    }

    @Test func meldingOverPriveKomtHooguitEenKeer() {
        let store = temporaryStore(), own = settings()
        let controller = TripController(store: store, settings: own)
        var sent: [String] = []
        controller.notifyLimit = { title, _, _ in sent.append(title) }
        controller.save(companyCar())

        controller.add(drive(399))
        #expect(sent.isEmpty)
        let second = drive(2)
        controller.add(second)
        #expect(sent == ["Je nadert je grens voor privé"])
        // Na een correctie onder de grens komt de melding bij de volgende keer weer.
        controller.edit(second.id) { $0.purpose = .business }
        #expect(own.sentLimitNotices.isEmpty)
        controller.edit(second.id) { $0.purpose = .personal }
        #expect(sent.count == 2)
        controller.add(drive(99))
        #expect(sent.count == 2)
        controller.add(drive(1))
        #expect(sent.last == "Boven je grens voor privé" && sent.count == 3)
        controller.add(drive(50))
        #expect(sent.count == 3)

        // Ritten die uit het bestand komen, zijn niet net bewaard.
        let reloaded = TripController(store: store, settings: own)
        #expect(reloaded.personalUse?.status == .late)
        #expect(own.sentLimitNotices.count == 2)
    }

    @Test func eigenAutoGeeftGeenMeldingOverPrive() {
        let controller = TripController(store: temporaryStore(), settings: settings())
        var sent = 0
        controller.notifyLimit = { _, _, _ in sent += 1 }
        controller.add(drive(600))
        #expect(sent == 0)
    }
}

/// Verzameld wat er gemeld werd, zodat de test geen echte meldingen nodig heeft.
@MainActor
private final class Recorder {
    var news: [String] = []
}

/// Verzonnen antwoorden van de RDW; een kenteken met klinkers bestaat niet.
private func rdw(apk: String, failing: String? = nil) -> @Sendable (URL) async throws -> Data {
    { url in
        let path = url.lastPathComponent
        if let failing, path.hasPrefix(failing) { throw URLError(.timedOut) }
        let json = switch path {
        case "m9d7-ebf2.json": #"[{"merk":"VOLKSWAGEN","handelsbenaming":"POLO","vervaldatum_apk":"\#(apk)","openstaande_terugroepactie_indicator":"Ja"}]"#
        case "8ys7-d773.json": #"[{"brandstof_omschrijving":"Benzine","brandstof_verbruik_gecombineerd_wltp":"5.400"}]"#
        case "t49b-isb7.json": #"[{"referentiecode_rdw":"ABC1","code_status":"O","status":"Openstaande terugroepactie"}]"#
        case "j9yg-7rg9.json": #"[{"referentiecode_rdw":"ABC1","omschrijving_defect":"Defect"}]"#
        default: "[]"
        }
        return Data(json.utf8)
    }
}

@MainActor
@Suite(.serialized) struct VoertuigTests {
    private func controller(_ store: TripStore) -> TripController {
        let controller = TripController(store: store, settings: settings())
        var car = Car()
        car.plate = "PO-LO-26"
        controller.save(car)
        return controller
    }

    @Test func gegevensBlijvenOfflineEnWerkenDeAutoBij() async {
        let store = temporaryStore()
        let first = controller(store)
        let recorder = Recorder()
        first.vehicle.notify = { recorder.news.append($0) }
        first.vehicle.download = rdw(apk: "20270315")
        await first.vehicle.refresh(using: first)
        #expect(first.car.hasRecall)
        #expect(first.car.inspectionDue != nil)
        #expect(first.car.factory == 5.4)
        #expect(recorder.news.isEmpty)

        // Een nieuwe APK-datum meldt de app, ook als een ander deel mislukt.
        first.vehicle.download = rdw(apk: "20280315", failing: "8ys7")
        await first.vehicle.refresh(using: first)
        #expect(recorder.news.count == 1)
        #expect(first.car.factory == 5.4)
        #expect(first.vehicle.message != nil)

        let second = TripController(store: store, settings: settings())
        #expect(second.vehicle.details(for: second.car.plate)?.openRecalls.first?.defect == "Defect")
    }

    @Test func anderKentekenWistDeOudeGegevens() async {
        let store = temporaryStore()
        let app = controller(store)
        app.vehicle.download = rdw(apk: "20270315")
        await app.vehicle.refresh(using: app)
        var car = app.car
        car.plate = "PO-LO-2"
        app.save(car)
        #expect(app.vehicle.details != nil)
        car.plate = "PO-LO-27"
        app.save(car)
        #expect(app.vehicle.details == nil)
        #expect(app.car.factory == nil)
        #expect(TripController(store: store, settings: settings()).vehicle.details == nil)
    }

    @Test func maandcontroleAlleenAlsDieAanStaat() async {
        let app = controller(temporaryStore())
        app.vehicle.download = rdw(apk: "20270315")
        await app.vehicle.checkIfDue(using: app)
        #expect(app.vehicle.details == nil)
        app.settings.checksRDWMonthly = true
        await app.vehicle.checkIfDue(using: app)
        #expect(app.vehicle.details != nil)
    }
}

extension RitTests {
    @Test func reizenBlijvenBewaardEnKomenTerugUitDeBackup() async throws {
        let sourceStore = temporaryStore()
        let journey = Journey(name: "Skivakantie", tripIDs: [UUID()])
        try sourceStore.save(journeys: [journey])
        let source = TripController(store: sourceStore, settings: settings())
        #expect(source.journeys == [journey])
        let file = try await source.backupFile()

        let store = temporaryStore()
        let target = TripController(store: store, settings: settings())
        let (backup, plan) = try await target.inspect(backup: file)
        #expect(plan.newJourneys == 1)
        #expect(target.apply(backup))
        #expect(TripController(store: store, settings: settings()).journeys == [journey])
        let (_, again) = try await target.inspect(backup: file)
        #expect(again.newJourneys == 0)
    }

    @Test func samenvoegenEnSplitsenHoudenDeRitInDeReis() async throws {
        let store = temporaryStore()
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let first = try drivenTrip(startingAt: start, latitude: 50, in: store)
        let second = try drivenTrip(startingAt: start.addingTimeInterval(3600), latitude: 50.27, in: store)
        // Alleen de tweede rit zit in de reis: na samenvoegen hoort de samengevoegde rit erbij.
        try store.save(journeys: [Journey(name: "Wintersport", tripIDs: [second.id])])
        let controller = TripController(store: store, settings: settings())
        controller.add(first)
        controller.add(second)
        #expect(await controller.merge(first, second))
        #expect(controller.journeys[0].tripIDs.contains(first.id))

        let merged = try #require(controller.trips.first)
        #expect(await controller.split(merged, at: start.addingTimeInterval(900)))
        let reloaded = TripController(store: store, settings: settings())
        #expect(reloaded.trips.count == 2)
        #expect(Set(reloaded.trips.map(\.id)).isSubset(of: reloaded.journeys[0].tripIDs))
    }

    @Test func rapportVanZestigRittenGeeftEenPDFVanMeerdereBladzijden() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let trips = (0..<60).map { number in
            var trip = Trip(purpose: .business, startedAt: start.addingTimeInterval(Double(number) * 86_400), startOdometer: 1000 + number * 30)
            trip.endedAt = trip.startedAt.addingTimeInterval(1800)
            trip.endOdometer = 1030 + number * 30
            trip.start = Place(latitude: 0, longitude: 0, address: "Voorbeeldstraat 1, Utrecht")
            trip.end = Place(latitude: 0, longitude: 0, address: "Kantoorweg 10, Amersfoort")
            return trip
        }
        let report = TaxReport(trips: trips, vehicle: TaxReport.Vehicle(brand: "Voorbeeld", model: "Model", plate: "PO-LO-26"),
                               interval: DateInterval(start: start, duration: 90 * 86_400))
        let files = try ReportPDF.files(for: report)
        let document = try #require(PDFDocument(url: files.pdf))
        #expect(document.pageCount > 1)
        #expect(document.string?.contains("PO-LO-26") == true)
        #expect(try String(contentsOf: files.csv, encoding: .utf8).contains("Kantoorweg 10"))
    }
}

/// Een kleine ZIP zonder CRC, met elk bestand onverpakt (0) of met deflate (8).
private func portalZip(_ files: [(name: String, content: String, method: Int)]) throws -> Data {
    func le(_ value: Int, _ length: Int) -> [UInt8] { (0..<length).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
    var data: [UInt8] = [], directory: [UInt8] = []
    for file in files {
        let name = Array(file.name.utf8), plain = Data(file.content.utf8), offset = data.count
        let packed = file.method == 0 ? plain : try (plain as NSData).compressed(using: .zlib) as Data
        let sizes = le(packed.count, 4) + le(plain.count, 4) + le(name.count, 2)
        data += le(0x0403_4b50, 4) + le(20, 2) + le(0, 2) + le(file.method, 2) + le(0, 8) + sizes + le(0, 2) + name + [UInt8](packed)
        directory += le(0x0201_4b50, 4) + le(20, 2) + le(20, 2) + le(0, 2) + le(file.method, 2) + le(0, 8) + sizes + le(0, 12)
            + le(offset, 4) + name
    }
    let start = data.count
    data += directory
    data += le(0x0605_4b50, 4) + le(0, 4) + le(files.count, 2) + le(files.count, 2) + le(directory.count, 4) + le(start, 4) + le(0, 2)
    return Data(data)
}

@MainActor
@Suite(.serialized) struct AutodataTests {
    private func json(_ field: String, _ value: String) -> String {
        "{\"vin\":\"VERZONNENVIN00001\",\"Data\":[{\"key\":\"k\",\"dataFieldName\":\"\(field)\",\"value\":\"\(value)\",\"timestampUtc\":\"2026-11-07T17:46:56.000Z\"}]}"
    }

    @Test func zipMetDeflateEnOnverpaktWordtGelezen() throws {
        let zip = try portalZip([("VERZONNENVIN00001_a.json", json("mileage", "12345"), 8), ("b.json", json("fuel_level_current_level", "22"), 0)])
        let result = try PortalImport.read(zip)
        #expect(result.values.odometer?.value == 12_345)
        #expect(result.values.fuelPercent?.value == 22)
        #expect(result.files == ["…_a.json", "b.json"])
    }

    @Test func standWordtAlleenOvergenomenAlsDieNietLagerIs() {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        controller.save(Refuel(date: Date().addingTimeInterval(-7200), liters: 30, odometer: 48_000))
        #expect(controller.adoptOdometer(47_000, at: Date()) == .lower(known: 48_000))
        #expect(controller.adoptOdometer(48_500, at: Date().addingTimeInterval(-86_400)) == .older)
        #expect(controller.adoptOdometer(48_500, at: Date().addingTimeInterval(-3600)) == .adopted)
        #expect(controller.adoptService(ServicePlan(km: 60_000)))
        let reloaded = TripController(store: store, settings: settings())
        #expect(reloaded.suggestedOdometer == 48_500)
        #expect(reloaded.car.serviceKm == 60_000)
    }

    private func file(_ name: String, _ content: String) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try portalZip([("a.json", content, 0)]).write(to: url)
        return url
    }

    @Test func meerZipsTellenLegeEnKapotteBestanden() throws {
        let empty = "{\"vin\":\"VERZONNENVIN00001\",\"Data\":[]}"
        let broken = try file("kapot.zip", "{}")
        try Data("geen zip".utf8).write(to: broken)
        let result = try PortalImport.read([
            file("a.zip", json("mileage", "12345")), file("b.zip", empty), broken,
            file("c.zip", json("cruising_range_combined", "420")),
        ])
        #expect(result.total == 4 && result.empty == 1 && result.unreadable == 1)
        #expect(result.values.odometer?.value == 12_345)
        #expect(result.values.rangeKm?.value == 420)
        let nothing = try PortalImport.read([file("leeg.zip", empty)])
        #expect(nothing.values.isEmpty && nothing.empty == 1)
    }

    @Test func bestandenVanVerschillendeAutosGevenNiets() throws {
        let other = json("mileage", "500").replacingOccurrences(of: "VERZONNENVIN00001", with: "DEMO0000000000002")
        let result = try PortalImport.read([file("a.zip", json("mileage", "12345")), file("b.zip", other)])
        #expect(result.differentCars)
        #expect(result.values.isEmpty)
    }

    @Test func oudeAutoBlijftLeesbaar() throws {
        let car = try JSONDecoder().decode(Car.self, from: Data(#"{"name":"Mijn Polo","tankLiters":40}"#.utf8))
        #expect(car.portalFuelReadAt == nil && car.portalFuelPercent == nil && car.portalRangeKm == nil)
    }

    @Test func tankmetingOvernemenEnWeigerenNaEenTankbeurt() {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        let measured = Date().addingTimeInterval(-3600)
        #expect(controller.adoptFuel(.init(percent: 50, rangeKm: 400, readAt: measured)) == .adopted)
        #expect(controller.fuelEstimate?.rangeKm == 400)
        #expect(controller.adoptFuel(.init(percent: 80, rangeKm: 600, readAt: measured.addingTimeInterval(-60))) == .older)
        #expect(TripController(store: store, settings: settings()).car.portalRangeKm == 400)

        let filled = Date().addingTimeInterval(-60)
        controller.save(Refuel(date: filled, liters: 20))
        // De meting telt niet meer mee: de schatting begint bij de volle tank.
        #expect(controller.fuelEstimate?.source == .fullTank)
        #expect(controller.fuelEstimate?.measuredAt == filled)
        #expect(controller.adoptFuel(.init(percent: 60, rangeKm: 450, readAt: measured)) == .refuelled(at: filled))
    }

    private func export(_ mileage: Int, _ time: String) throws -> PortalImport.Result {
        func entry(_ name: String, _ value: String) -> String {
            "{\"dataFieldName\":\"\(name)\",\"value\":\"\(value)\",\"timestampUtc\":\"\(time)\"}"
        }
        let entries = [entry("mileage", String(mileage)), entry("fuel_level_current_level", "40"), entry("iets_nieuws", "true")]
        return try PortalImport.read(portalZip([("a.json", "{\"vin\":\"VERZONNENVIN00001\",\"Data\":[\(entries.joined(separator: ","))]}", 0)]))
    }

    @Test func importBewaartEnOverleeftHerstart() throws {
        let store = temporaryStore()
        let controller = TripController(store: store, settings: settings())
        let found = try export(48_000, "2026-11-07T10:00:00Z")
        let outcome = controller.importPortal(found.measurements, values: found.values)
        #expect(outcome == .init(stored: true, odometer: .adopted, fuel: .adopted))
        let reloaded = TripController(store: store, settings: settings())
        #expect(reloaded.portalFields == controller.portalFields && reloaded.portalFields.count == 3)
        #expect(reloaded.suggestedOdometer == 48_000)
        #expect(reloaded.car.portalFuelPercent == 40)
        // Onderhoud blijft zoals je het zelf invulde.
        #expect(reloaded.car.serviceKm == nil)

        // Een ouder en een leeg bestand veranderen niets.
        let older = try export(47_000, "2026-10-01T10:00:00Z")
        let second = reloaded.importPortal(older.measurements, values: older.values)
        #expect(second.odometer == .lower(known: 48_000) && second.fuel == .older)
        _ = reloaded.importPortal([], values: CarData())
        #expect(reloaded.portalFields == controller.portalFields)
        #expect(TripController(store: store, settings: settings()).portalFields == controller.portalFields)
        #expect(reloaded.car == controller.car)

        reloaded.clearPortalData()
        #expect(reloaded.portalFields.isEmpty)
        let cleared = TripController(store: store, settings: settings())
        #expect(cleared.portalFields.isEmpty && cleared.suggestedOdometer == 48_000)
    }

    @Test func importWeigertEenLagereStand() throws {
        let controller = TripController(store: temporaryStore(), settings: settings())
        controller.save(Refuel(date: Date().addingTimeInterval(-7200), liters: 30, odometer: 50_000))
        let found = try export(48_000, "2026-11-07T10:00:00Z")
        #expect(controller.importPortal(found.measurements, values: found.values).odometer == .lower(known: 50_000))
        #expect(controller.car.odometerReading == nil)
        #expect(!controller.portalFields.isEmpty)
    }

    @Test func onleesbaarVolkswagenBestandLaatDeAppWerken() throws {
        let store = temporaryStore()
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let file = store.folder.appending(path: "volkswagen.json")
        try Data("kapot".utf8).write(to: file)
        let controller = TripController(store: store, settings: settings())
        #expect(controller.portalFields.isEmpty && controller.problem != nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let found = try export(48_000, "2026-11-07T10:00:00Z")
        #expect(controller.importPortal(found.measurements, values: found.values).stored)
        #expect(TripController(store: store, settings: settings()).portalFields.count == 3)
    }
}
