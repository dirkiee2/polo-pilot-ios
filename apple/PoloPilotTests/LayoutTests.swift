import Foundation
import PoloCore
import SwiftUI
import Testing
import UIKit
@testable import PoloPilot

private func layoutStore() -> TripStore {
    TripStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
}

@MainActor
private func layoutSettings() -> Settings { Settings(defaults: UserDefaults(suiteName: UUID().uuidString)!) }

@MainActor
@Suite struct LayoutTests {
    private func openTrip(hoursAgo: Double) -> Trip {
        var trip = Trip(startedAt: Date().addingTimeInterval(-hoursAgo * 3600))
        trip.endedAt = trip.startedAt.addingTimeInterval(1800)
        trip.gpsMeters = 10_000
        trip.needsReview = true
        return trip
    }

    @Test func allesKloptBewaartDeKeuzesInEenKeer() {
        let store = layoutStore()
        let controller = TripController(store: store, settings: layoutSettings())
        let first = openTrip(hoursAgo: 5), second = openTrip(hoursAgo: 3), later = openTrip(hoursAgo: 1)
        for trip in [first, second, later] { controller.add(trip) }
        #expect(controller.confirmReview([first.id: .business, second.id: .personal]))

        let reloaded = TripController(store: store, settings: layoutSettings()).trips
        #expect(reloaded.first { $0.id == first.id }?.purpose == .business)
        #expect(reloaded.first { $0.id == first.id }?.needsReview == false)
        #expect(reloaded.first { $0.id == second.id }?.needsReview == false)
        // Wat niet in de lijst stond, blijft open.
        #expect(reloaded.first { $0.id == later.id }?.needsReview == true)
    }

    @Test func kaartNogInstellenBlijftWeg() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let settings = Settings(defaults: defaults)
        #expect(!settings.hidesSetup)
        settings.hidesSetup = true
        #expect(Settings(defaults: defaults).hidesSetup)
    }

    private func show(_ section: LogSection) async throws -> (window: UIWindow, picker: UISegmentedControl) {
        let controller = TripController(store: layoutStore(), settings: layoutSettings())
        for hours in 1...30 { controller.add(openTrip(hoursAgo: Double(hours) * 30)) }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: LogScreen(section: .constant(section), requestedTrip: .constant(nil)).environment(controller))
        window.isHidden = false
        try await Task.sleep(for: .seconds(2))
        window.layoutIfNeeded()
        return (window, try #require(window.all(UISegmentedControl.self).first { $0.titleForSegment(at: 0) == "Ritten" }))
    }

    @Test func schakelaarStaatOpBeideDelenEvenHoog() async throws {
        let trips = try await show(.trips), stats = try await show(.stats)
        defer { (trips.window.isHidden, stats.window.isHidden) = (true, true) }
        let first = trips.picker.convert(trips.picker.bounds, to: trips.window)
        let second = stats.picker.convert(stats.picker.bounds, to: stats.window)
        #expect(abs(first.minY - second.minY) <= 1, "Ritten \(first), Statistiek \(second)")
        #expect(abs(first.minX - second.minX) <= 1 && abs(first.width - second.width) <= 1, "Ritten \(first), Statistiek \(second)")
    }

    /// Trek je de pagina omlaag, dan zakt de grote titel. De schakelaar eronder moet dan meebewegen.
    @Test(arguments: [LogSection.trips, .stats])
    func titelSchuiftNietOverDeSchakelaar(section: LogSection) async throws {
        let (window, picker) = try await show(section)
        defer { window.isHidden = true }
        let scroll = try #require(window.all(UIScrollView.self).max { $0.bounds.height * $0.bounds.width < $1.bounds.height * $1.bounds.width })
        let top = -scroll.adjustedContentInset.top
        func titleFrame() throws -> CGRect {
            let labels = window.all(UILabel.self).filter { $0.text == "Ritten" && !$0.isDescendant(of: picker) && $0.font.pointSize > 28 }
            let label = try #require(labels.first)
            return label.convert(label.bounds, to: window)
        }
        for pull in [0.0, 20, 40, 60] {
            scroll.setContentOffset(CGPoint(x: 0, y: top - pull), animated: false)
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            let title = try titleFrame(), control = picker.convert(picker.bounds, to: window)
            #expect(title.maxY <= control.minY + 1, "\(pull) pt omlaag: titel tot \(title.maxY), schakelaar vanaf \(control.minY)")
        }
    }
}

private extension UIView {
    func all<T: UIView>(_ type: T.Type) -> [T] {
        subviews.flatMap { view in [view as? T].compactMap { $0 } + view.all(type) }
    }
}
