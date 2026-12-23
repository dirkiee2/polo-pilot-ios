#if DEBUG
import Foundation
import PoloCore

/// Fictieve gegevens voor schermafdrukken. Start met `-demo rit`, `-demo startvenster`, enzovoort.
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
        if ["rit", "waarschuwing", "pauze", "auto-rijdt"].contains(screen) { active = trip(now: now, low: screen == "waarschuwing") }
        if screen == "pauze" { active?.pause(at: now.addingTimeInterval(-600)) }
        if screen == "auto-leeg" { return }
        var car = Car()
        // Klinkers komen niet voor op Nederlandse kentekens, dus dit is van niemand.
        car.plate = "PO-LO-26"
        car.inspectionDue = now.addingTimeInterval(400 * 86_400)
        car.serviceKm = 60_000
        controller.save(car)
        // Alleen in het geheugen, zodat de andere schermen van een vorige start niets overhouden.
        let showsPlaces = screen == "plekken" || screen == "nakijken"
        controller.loadDemo(active: active, trips: trips(now: now) + (showsPlaces ? placeTrips(now: now) : []),
                            refuels: refuels(now: now), route: route(now: now), places: showsPlaces ? places : [])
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
        long.gpsMeters = 409_300
        long.breaks = [Break(start: long.startedAt.addingTimeInterval(7000), end: long.startedAt.addingTimeInterval(8500))]
        long.consumption = 5.9
        long.pricePerLiter = 1.899
        long.start = Place(latitude: 52.06, longitude: 5.11, address: "Voorbeeldstraat 1, Utrecht")
        long.end = Place(latitude: 50.09, longitude: 8.6, address: "Musterstraße 2, Frankfurt")
        var short = Trip(purpose: .business, startedAt: now.addingTimeInterval(-5 * 86_400))
        short.endedAt = short.startedAt.addingTimeInterval(2400)
        short.gpsMeters = 38_400
        short.start = Place(latitude: 52, longitude: 5, address: "Voorbeeldstraat 1, Utrecht")
        short.end = Place(latitude: 52, longitude: 5, address: "Kantoorweg 10, Amersfoort")
        let older = [(35, 620.0), (68, 410.0), (95, 880.0), (128, 540.0), (155, 300.0)].map { days, km in
            var trip = Trip(startedAt: now.addingTimeInterval(-Double(days) * 86_400))
            trip.endedAt = trip.startedAt.addingTimeInterval(km / 85 * 3600)
            trip.gpsMeters = km * 1000
            return trip
        }
        if screen == "sluitcontrole" {
            // Tussen deze zakelijke rit en de lange rit daarna ontbreken 162 km.
            short.startOdometer = 46_900
            short.endOdometer = 46_938
        }
        return [long, short] + older
    }

    /// Grove lijn van Utrecht naar Frankfurt, met een halfuur pauze.
    static func route(now: Date) -> [RoutePoint] {
        let stops: [(Double, Double)] = [(52.06, 5.11), (52.00, 5.95), (51.86, 6.20), (51.53, 6.87), (50.96, 7.06), (50.78, 7.27),
                                         (50.44, 7.83), (50.40, 8.08), (50.09, 8.60)]
        let start = now.addingTimeInterval(-3 * 86_400)
        var points: [RoutePoint] = []
        for leg in 0..<(stops.count - 1) {
            for step in 0..<40 {
                let part = Double(step) / 40, index = Double(leg * 40 + step)
                let driven = index * 46
                points.append(RoutePoint(time: start.addingTimeInterval(driven < 7000 ? driven : driven + 1500),
                                         latitude: stops[leg].0 + (stops[leg + 1].0 - stops[leg].0) * part,
                                         longitude: stops[leg].1 + (stops[leg + 1].1 - stops[leg].1) * part, speed: 27 + 6 * sin(index / 9)))
            }
        }
        return points
    }

    static func refuels(now: Date) -> [Refuel] {
        [Refuel(date: now.addingTimeInterval(-3 * 86_400 + 7300), liters: 31.2, total: 55.85, odometer: 47_290, station: "Aral"),
         Refuel(date: now.addingTimeInterval(-13 * 86_400), liters: 33.4, total: 62.76, odometer: 46_760, station: "Tango"),
         Refuel(date: now.addingTimeInterval(-24 * 86_400), liters: 35.1, total: 66.30, odometer: 46_190, station: "Shell"),
         Refuel(date: now.addingTimeInterval(-45 * 86_400), liters: 36.8, total: 69.10, odometer: 45_560, station: "Shell"),
         Refuel(date: now.addingTimeInterval(-70 * 86_400), liters: 33.0, total: 61.05, odometer: 45_020, station: "Tango")]
    }

    /// Verzonnen plekken rond Utrecht en Amersfoort.
    static let places = [
        KnownPlace(name: "Thuis", latitude: 52.060, longitude: 5.110, kind: .home),
        KnownPlace(name: "Werk", latitude: 52.160, longitude: 5.390, radius: 200, kind: .work),
    ]

    /// Drie ritten om na te kijken, en vaak genoeg bij dezelfde naamloze plek voor een voorstel.
    static func placeTrips(now: Date) -> [Trip] {
        let home = Place(latitude: 52.060, longitude: 5.110, address: "Voorbeeldstraat 1, Utrecht")
        let work = Place(latitude: 52.160, longitude: 5.390, address: "Kantoorweg 10, Amersfoort")
        let club = Place(latitude: 52.090, longitude: 5.180, address: "Sportlaan 3, Zeist")
        let drives: [(hoursAgo: Double, from: Place, to: Place, km: Double, review: Bool)] = [
            (3, work, home, 27.4, true), (12, home, work, 27.1, true), (27, home, club, 8.2, true),
            (75, home, club, 8.4, false), (170, home, club, 8.1, false),
        ]
        return drives.map { drive in
            var trip = Trip(purpose: drive.review && drive.to != club ? .business : .personal,
                            startedAt: now.addingTimeInterval(-drive.hoursAgo * 3600))
            trip.endedAt = trip.startedAt.addingTimeInterval(drive.km * 75)
            trip.gpsMeters = drive.km * 1000
            trip.start = drive.from
            trip.end = drive.to
            trip.needsReview = drive.review
            return trip
        }
    }

    static let stations = [
        FuelStation(id: "1", name: "JET Tankstelle", address: "Musterweg 4, Kufstein", latitude: 47.58, longitude: 12.17,
                    distanceKm: 1.1, price: 1.668, isOpen: true, product: "Super 95"),
        FuelStation(id: "2", name: "eni", address: "Beispielstraße 12, Kufstein", latitude: 47.57, longitude: 12.16,
                    distanceKm: 1.8, price: 1.669, isOpen: true, product: "Super 95"),
    ]
}
#endif
