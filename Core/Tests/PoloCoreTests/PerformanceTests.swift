import Foundation
import Testing
@testable import PoloCore

/// Meet de berekeningen van de schermen met een jaar aan verzonnen ritten en print de tijden.
/// Bewust zonder tijdsgrens: een trage CI-machine mag hier niet op vallen.
@Suite(.serialized) struct PerformanceTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "nl_NL")
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static let places = [
        KnownPlace(name: "Thuis", latitude: 52.06, longitude: 5.11, kind: .home),
        KnownPlace(name: "Werk", latitude: 52.16, longitude: 5.39, kind: .work),
    ]

    /// Nieuwste eerst, zoals in de app.
    private static let trips: [Trip] = (0..<1000).map { index in
        var trip = Trip(purpose: index % 3 == 0 ? .business : .personal,
                        startedAt: now.addingTimeInterval(-Double(index) * 365 * 86_400 / 1000), startOdometer: 90_000 - index * 30)
        trip.endedAt = trip.startedAt.addingTimeInterval(1800)
        trip.endOdometer = 90_000 - index * 30 + 28
        trip.gpsMeters = 28_000
        trip.breaks = index % 5 == 0 ? [Break(start: trip.startedAt.addingTimeInterval(600), end: trip.startedAt.addingTimeInterval(900))] : []
        trip.start = Place(latitude: 52.06 + Double(index % 7) * 0.01, longitude: 5.11, address: "Voorbeeldstraat \(index % 7)")
        trip.end = Place(latitude: 52.16 + Double(index % 4) * 0.01, longitude: 5.39, address: "Kantoorweg \(index % 4)")
        return trip
    }

    private static let refuels: [Refuel] = (0..<60).map { index in
        Refuel(date: now.addingTimeInterval(-Double(index) * 6 * 86_400), liters: 30, total: 57, odometer: 90_000 - index * 500)
    }

    private static let route = Route(points: (0..<500).map { index in
        RoutePoint(time: now.addingTimeInterval(Double(index) * 4), latitude: 52 + Double(index) * 0.001,
                   longitude: 5 + sin(Double(index) / 20) * 0.02, speed: 27)
    })

    /// Gemiddelde over tien keer, in milliseconden.
    private func measure(_ name: String, _ work: () -> Void) {
        let clock = ContinuousClock()
        work()
        let elapsed = clock.measure { for _ in 0..<10 { work() } } / 10
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("Meting \(name): \(String(format: "%.2f", ms)) ms")
    }

    @Test func beginscherm() {
        let car = Car(), trips = Self.trips, refuels = Self.refuels, calendar = Self.calendar, now = Self.now
        measure("beginscherm, één opbouw") {
            // Zelfde aanroepen als `CarScreen`: stand (body en tankmeter), tankmeter, verbruik en de maanden.
            _ = CarEstimate.odometer(trips: trips, refuels: refuels, now: now)
            _ = CarEstimate.current(car: car, trips: trips, refuels: refuels, now: now)
            _ = FuelLog.consumption(refuels)
            _ = Statistics.recentMonths(trips, count: 6, now: now, calendar: calendar)
            _ = PlaceRules.label(trips.first?.end, in: Self.places)
        }
        measure("widgetgegevens") {
            _ = WidgetCar(trips: trips, car: car, odometer: CarEstimate.odometer(trips: trips, refuels: refuels, now: now),
                          fuel: nil, now: now, calendar: calendar)
        }
    }

    @Test func rapport() {
        var trips = Self.trips
        // Zo ziet een jaar automatische ritten eruit: bijna nooit een ingevulde stand.
        for index in trips.indices { (trips[index].startOdometer, trips[index].endOdometer) = (nil, nil) }
        let refuels = Self.refuels, interval = DateInterval(start: Self.now.addingTimeInterval(-365 * 86_400), end: Self.now)
        measure("rapport met geschatte standen") {
            _ = TaxReport(trips: trips, vehicle: TaxReport.Vehicle(brand: "", model: "", plate: ""), interval: interval, refuels: refuels)
        }
        measure("sluitcontrole") { _ = OdometerCheck.issues(trips: trips, refuels: refuels) }
    }

    @Test func statistiek() {
        for period in StatsPeriod.allCases {
            measure("statistiek \(period.label)") {
                _ = Statistics(trips: Self.trips, refuels: Self.refuels, interval: period.interval(now: Self.now, calendar: Self.calendar),
                               step: period.step, calendar: Self.calendar)
            }
        }
    }

    @Test func rittenlijst() {
        let trips = Self.trips, calendar = Self.calendar
        measure("rittenlijst, maanden en jaartotalen") {
            // Zelfde berekening als in `LogScreen`.
            _ = trips.filter(\.needsReview).count
            _ = Dictionary(grouping: trips) { calendar.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt }
                .map { (start: $0.key, trips: $0.value.sorted { $0.startedAt > $1.startedAt }) }
                .sorted { $0.start > $1.start }
            let year = calendar.component(.year, from: Self.now)
            for purpose in TripPurpose.allCases {
                _ = trips.filter { $0.purpose == purpose && calendar.component(.year, from: $0.startedAt) == year }
                    .reduce(0) { $0 + $1.distanceKm }
            }
        }
        measure("rittenlijst, plaatsnamen van 20 regels") {
            for trip in trips.prefix(20) {
                _ = PlaceRules.label(trip.start, in: Self.places)
                _ = PlaceRules.label(trip.end, in: Self.places)
            }
        }
        measure("sluitcontrole (alleen na een wijziging)") { _ = OdometerCheck.issues(trips: trips) }
    }

    @Test func route() {
        let text = Route.text(for: Self.route.points)
        measure("route van 500 punten lezen") { _ = Route(text: text) }
        measure("route van 500 punten vereenvoudigen") { _ = Self.route.simplifiedSegments() }
        print("Meting punten op de minikaart: \(Self.route.simplifiedSegments().map(\.count).reduce(0, +)) van 500")
    }
}
