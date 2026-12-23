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

    @Test func onleesbaarBestandWordtApartGezet() throws {
        let store = temporaryStore()
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data("kapot".utf8).write(to: store.folder.appending(path: "ritten.json"))
        let controller = TripController(store: store, settings: settings())
        #expect(controller.problem != nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: store.folder.path)
        #expect(files.contains { $0.hasPrefix("ritten-onleesbaar-") })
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
