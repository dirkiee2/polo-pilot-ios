import Foundation
import Testing
@testable import PoloCore

private let t0 = Date(timeIntervalSince1970: 1_798_264_800) // 26 december 2026, 07:00 in Nederland
private let day: TimeInterval = 86_400

private func sample(_ step: Int, seconds: Double, speed: Double = 30) -> GeoSample {
    GeoSample(time: t0 + seconds, latitude: 50 + Double(step) * 0.00027, longitude: 8, accuracy: 5, speed: speed)
}

@Suite struct RouteOpnemen {
    @Test func dunUitTotEenPuntPerVierSeconden() {
        var a = ActiveTrip(trip: Trip(startedAt: t0), plan: TripPlan())
        for i in 0...60 { _ = a.receive([sample(i, seconds: Double(i))], now: t0 + Double(i)) }
        let points = a.takeRoute()
        #expect(points.count == 16)
        #expect(a.takeRoute().isEmpty)
    }

    @Test func laatstePuntKomtErBijHetAfrondenBij() {
        var a = ActiveTrip(trip: Trip(startedAt: t0), plan: TripPlan())
        for i in 0...6 { _ = a.receive([sample(i, seconds: Double(i))], now: t0 + Double(i)) }
        let points = a.takeRoute(closing: true)
        #expect(points.map { $0.time.timeIntervalSince(t0) } == [0, 4, 6])
        #expect(a.takeRoute(closing: true).isEmpty)
    }

    @Test func uitvalVanGpsGeeftEenNieuwStuk() {
        var a = ActiveTrip(trip: Trip(startedAt: t0), plan: TripPlan())
        for (step, seconds) in [(0, 0.0), (5, 5), (10, 10), (400, 400), (405, 405)] {
            _ = a.receive([sample(step, seconds: seconds)], now: t0 + seconds)
        }
        let route = Route(points: a.takeRoute())
        #expect(a.trip.hasGap)
        #expect(route.segments.map(\.count) == [3, 2])
    }

    @Test func uitEnWeerAanGeeftEenNieuwStuk() {
        var a = ActiveTrip(trip: Trip(startedAt: t0), plan: TripPlan())
        var saved: [RoutePoint] = []
        for i in 0..<60 {
            _ = a.receive([sample(i, seconds: Double(i))], now: t0 + Double(i))
            if (20..<40).contains(i) { a.skipRoute() } else { saved += a.takeRoute() }
        }
        #expect(Route(points: saved).segments.count == 2)
    }

    /// Een lopende rit uit build 2 kent de routevelden nog niet en moet na de update gewoon doorlopen.
    @Test func ritUitVorigeVersieBlijftLeesbaar() throws {
        var a = ActiveTrip(trip: Trip(startedAt: t0), plan: TripPlan())
        _ = a.receive([sample(0, seconds: 0)], now: t0)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any])
        #expect(json.removeValue(forKey: "pendingRoute") != nil)
        #expect(json.removeValue(forKey: "lastRouteTime") != nil)
        var old = try JSONDecoder().decode(ActiveTrip.self, from: JSONSerialization.data(withJSONObject: json))
        _ = old.receive([sample(5, seconds: 5)], now: t0 + 5)
        #expect(old.takeRoute().count == 1)
    }
}

@Suite struct RouteBestand {
    private let points: [RoutePoint] = (0..<5).map { (index: Int) -> RoutePoint in
        let latitude: Double = [47.5, 47.51, 47.52, 47.53, 47.54][index]
        let speed: Double? = index == 2 ? nil : 30
        return RoutePoint(time: t0 + Double(index * 4), latitude: latitude, longitude: 12.25, speed: speed, startsSegment: index == 3)
    }

    @Test func heenEnTerug() { #expect(Route(text: Route.text(for: points)).points == points) }

    @Test func afgebrokenRegelKostEenPunt() {
        let text = String(Route.text(for: Array(points[0..<2])).dropLast(8)) + Route.text(for: Array(points[2...]))
        #expect(Route(text: text).points == [points[0]] + points[2...])
    }

    @Test func dubbelOpgeslagenStukTeltEenKeer() {
        #expect(Route(text: Route.text(for: points) + Route.text(for: Array(points[2...]))).points == points)
    }

    @Test func topsnelheidNegeertEenUitschieter() {
        let route = Route(points: [30, 31, 32, 60, 33, 30].enumerated().map {
            RoutePoint(time: t0 + Double($0.offset), latitude: 50, longitude: 8, speed: $0.element)
        })
        #expect(abs((route.topSpeed ?? 0) - 32 * 3.6) < 0.001)
    }

    @Test func vindtDePlekVanEenPauze() {
        #expect(Route(points: points).point(at: t0 + 9)?.time == t0 + 8)
        #expect(Route(points: points).point(at: t0 - 3600) == nil)
    }
}

@Suite struct Tankbeurten {
    private func full(_ days: Double, _ odometer: Int?, _ liters: Double, _ total: Double? = nil, isFull: Bool = true, missed: Bool = false) -> Refuel {
        Refuel(date: t0 + days * day, liters: liters, total: total, odometer: odometer, isFull: isFull, missedPrevious: missed)
    }

    @Test func eersteTankbeurtGeeftGeenVerbruik() { #expect(FuelLog.consumption([full(0, 1000, 40)]).isEmpty) }

    @Test func halveTankTeltMeeTotDeVolgendeVolle() {
        let result = FuelLog.consumption([full(2, 1700, 30, 60), full(0, 1000, 40, 70), full(1, 1400, 12, 24, isFull: false)])
        #expect(result.count == 1)
        #expect(result.first?.km == 700)
        #expect(result.first.map { abs($0.per100 - 6) < 0.0001 } == true)
        #expect(FuelLog.costPerKm(result).map { abs($0 - 0.12) < 0.0001 } == true)
    }

    @Test func gemisteTankbeurtGeeftGeenOnzin() {
        let result = FuelLog.consumption([full(0, 1000, 40), full(1, 2300, 38, missed: true), full(2, 2900, 36)])
        #expect(result.map(\.km) == [600])
    }

    @Test func volleTankZonderStandTeltDoor() {
        let result = FuelLog.consumption([full(0, 1000, 40), full(1, nil, 30), full(2, 2000, 30)])
        #expect(result.map(\.liters) == [60])
        #expect(result.first?.cost == nil)
    }

    @Test func typefoutInDeStandVerpestHetGemiddeldeNiet() {
        let low = FuelLog.consumption([full(0, 48_000, 35), full(1, 4860, 36), full(2, 49_200, 36), full(3, 49_800, 36)])
        #expect(low.map(\.km) == [600])
        let high = FuelLog.consumption([full(0, 48_000, 35), full(1, 486_000, 36), full(2, 49_200, 36), full(3, 49_800, 36)])
        #expect(high.map(\.km) == [600])
    }

    @Test func lagereStandGeeftGeenVerbruik() {
        #expect(FuelLog.consumption([full(0, 5000, 40), full(1, 4000, 30)]).isEmpty)
    }

    @Test func literprijs() {
        #expect(full(0, nil, 40, 72).pricePerLiter == 1.8)
        #expect(full(0, nil, 40).pricePerLiter == nil)
    }

    @Test func export() {
        let csv = TripExport.csv([full(0, 1000, 40, 72), full(1, 1500, 30, 54)], timeZone: TimeZone(identifier: "Europe/Amsterdam")!)
        #expect(csv.contains("2026-12-27;07:00;;;1500;30,00;54,00;1,800;ja;6,0"))
    }
}

@Suite struct Totalen {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func trip(_ days: Double, km: Double, _ purpose: TripPurpose = .personal, hours: Double = 1) -> Trip {
        var trip = Trip(purpose: purpose, startedAt: t0 + days * day)
        trip.gpsMeters = km * 1000
        trip.endedAt = trip.startedAt + hours * 3600
        return trip
    }

    @Test func maandTeltAlleenDieMaand() {
        let trips = [trip(0, km: 900, hours: 9), trip(1, km: 100, .business), trip(10, km: 50), trip(-40, km: 70)]
        let interval = StatsPeriod.month.interval(now: t0, calendar: calendar)
        let stats = Statistics(trips: trips, refuels: [], interval: interval, step: .day, calendar: calendar)
        #expect(stats.tripCount == 2)
        #expect(stats.km == 1000)
        #expect(stats.businessKm == 100)
        #expect(stats.averageSpeed == 100)
        #expect(stats.longestKm == 900)
        #expect(stats.bars.count == 2)
    }

    @Test func verbruikGebruiktDeVolleTankVanDeVorigeMaand() {
        let refuels = [Refuel(date: t0 - 30 * day, liters: 40, total: 70, odometer: 1000), Refuel(date: t0, liters: 30, odometer: 1500)]
        let interval = StatsPeriod.month.interval(now: t0, calendar: calendar)
        let stats = Statistics(trips: [], refuels: refuels, interval: interval, step: .day, calendar: calendar)
        #expect(stats.consumption == 6)
        #expect(stats.refuelCount == 1)
        #expect(stats.paidIsIncomplete)
        #expect(stats.averageSpeed == nil)
    }

    @Test func vorigeMaandVanaf31Maart() {
        let march = calendar.date(from: DateComponents(year: 2027, month: 3, day: 31, hour: 12))!
        let interval = StatsPeriod.month.interval(offset: -1, now: march, calendar: calendar)
        #expect(interval?.start == calendar.date(from: DateComponents(year: 2027, month: 2, day: 1)))
        #expect(StatsPeriod.all.interval(now: march, calendar: calendar) == nil)
    }
}
