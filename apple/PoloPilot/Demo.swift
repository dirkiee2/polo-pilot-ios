#if DEBUG
import Foundation
import PoloCore

/// Fictieve gegevens voor schermafdrukken. Start met `-demo rit`, `-demo waarschuwing`, enzovoort.
@MainActor
enum Demo {
    nonisolated static var screen: String? { UserDefaults.standard.string(forKey: "demo") }

    static func apply(to controller: TripController) {
        guard let screen else { return }
        if screen == "rijden" {
            // Een echte rit met gesimuleerde GPS, om opname op de achtergrond te controleren.
            controller.discard()
            controller.start(TripStart(rangeKm: 310, stopKm: 235, stopName: "Rustplaats"))
            return
        }
        let now = Date()
        var active: ActiveTrip?
        if ["rit", "waarschuwing", "pauze"].contains(screen) { active = trip(now: now, low: screen == "waarschuwing") }
        if screen == "pauze" { active?.pause(at: now.addingTimeInterval(-600)) }
        controller.loadDemo(active: active, trips: trips(now: now))
    }

    static func trip(now: Date, low: Bool) -> ActiveTrip {
        let start = now.addingTimeInterval(-85 * 60)
        var active = ActiveTrip(trip: Trip(startedAt: start, startOdometer: 48_215), plan: TripPlan())
        active.setRange(km: low ? 200 : 430, at: start)
        active.setStop(km: low ? nil : 235, name: low ? nil : "Rustplaats", at: start)
        for minute in 0...84 {
            _ = active.receive([GeoSample(time: start.addingTimeInterval(Double(minute) * 60), latitude: 50 + Double(minute) * 0.0156,
                                          longitude: 9, accuracy: 8, speed: 29)], now: start.addingTimeInterval(Double(minute) * 60))
        }
        return active
    }

    static func trips(now: Date) -> [Trip] {
        var long = Trip(startedAt: now.addingTimeInterval(-3 * 86_400), startOdometer: 47_100)
        long.endedAt = long.startedAt.addingTimeInterval(4.5 * 3600)
        long.endOdometer = 47_512
        long.breaks = [Break(start: long.startedAt.addingTimeInterval(7000), end: long.startedAt.addingTimeInterval(8500))]
        long.consumption = 5.9
        long.pricePerLiter = 1.899
        long.start = Place(latitude: 52, longitude: 5, address: "Voorbeeldstraat 1, Utrecht")
        long.end = Place(latitude: 50, longitude: 8, address: "Musterstraße 2, Frankfurt")
        var short = Trip(purpose: .business, startedAt: now.addingTimeInterval(-5 * 86_400))
        short.endedAt = short.startedAt.addingTimeInterval(2400)
        short.gpsMeters = 38_400
        short.start = Place(latitude: 52, longitude: 5, address: "Voorbeeldstraat 1, Utrecht")
        short.end = Place(latitude: 52, longitude: 5, address: "Kantoorweg 10, Amersfoort")
        return [long, short]
    }

    static let stations = [
        FuelStation(id: "1", name: "JET Tankstelle", address: "Musterweg 4, Kufstein", latitude: 47.58, longitude: 12.17,
                    distanceKm: 1.1, price: 1.668, isOpen: true, product: "Super 95"),
        FuelStation(id: "2", name: "eni", address: "Beispielstraße 12, Kufstein", latitude: 47.57, longitude: 12.16,
                    distanceKm: 1.8, price: 1.669, isOpen: true, product: "Super 95"),
    ]
}
#endif
