import Foundation
import Testing
@testable import PoloCore

private let t = Date(timeIntervalSince1970: 1_780_000_000)

private func trip(from: TimeInterval, to: TimeInterval, meters: Double, start: Double? = nil, end: Double? = nil) -> Trip {
    var trip = Trip(startedAt: t + from)
    trip.endedAt = t + to
    trip.gpsMeters = meters
    trip.start = start.map { Place(latitude: $0, longitude: 5) }
    trip.end = end.map { Place(latitude: $0, longitude: 5) }
    return trip
}

private func point(_ seconds: TimeInterval, _ latitude: Double, starts: Bool = false) -> RoutePoint {
    RoutePoint(time: t + seconds, latitude: latitude, longitude: 5, speed: 20, startsSegment: starts)
}

@Suite struct Samenvoegen {
    @Test func alleenAfgerondeRittenZonderOverlap() {
        let a = trip(from: 0, to: 600, meters: 1000)
        var open = trip(from: 700, to: 900, meters: 1000)
        open.endedAt = nil
        #expect(TripEditing.canMerge(a, trip(from: 600, to: 900, meters: 1)))
        #expect(!TripEditing.canMerge(a, trip(from: 300, to: 900, meters: 1)))
        #expect(!TripEditing.canMerge(a, open))
        #expect(!TripEditing.canMerge(a, a))
        #expect(TripEditing.merge(a, open) == nil)
    }

    @Test func chronologischMetTussentijdAlsPauze() throws {
        var a = trip(from: 0, to: 600, meters: 8000, start: 52, end: 52.07)
        a.startOdometer = 100
        a.breaks = [Break(start: t + 100, end: t + 200)]
        a.note = "Naar Voorbeeldstad"
        var b = trip(from: 900, to: 2000, meters: 20_000, start: 52.07, end: 52.25)
        b.endOdometer = 129
        b.purpose = .business
        b.note = "Naar Voorbeeldstad"
        let merged = try #require(TripEditing.merge(b, a))
        #expect(merged.id == a.id)
        #expect(merged.startedAt == t && merged.endedAt == t + 2000)
        #expect(merged.startOdometer == 100 && merged.endOdometer == 129)
        #expect(merged.start == a.start && merged.end == b.end)
        #expect(merged.gpsMeters == 28_000)
        #expect(!merged.hasGap)
        #expect(merged.breaks == [Break(start: t + 100, end: t + 200), Break(start: t + 600, end: t + 900, automatic: true)])
        #expect(merged.purpose == .business)
        #expect(merged.note == "Naar Voorbeeldstad")
    }

    @Test func korteTussentijdIsGeenPauzeEnSprongTeltMee() throws {
        let a = trip(from: 0, to: 600, meters: 8000, end: 52)
        let b = trip(from: 660, to: 900, meters: 1000, start: 52.1)
        let merged = try #require(TripEditing.merge(a, b))
        #expect(merged.breaks.isEmpty)
        #expect(merged.hasGap)
        #expect(abs(merged.gpsMeters - 9000 - 11_119) < 5)
    }

    @Test func verbruikGewogenOfOnbekend() throws {
        var a = trip(from: 0, to: 600, meters: 10_000)
        var b = trip(from: 700, to: 900, meters: 30_000)
        a.consumption = 4
        b.consumption = 6
        a.pricePerLiter = 2
        let merged = try #require(TripEditing.merge(a, b))
        #expect(merged.consumption == 5.5)
        #expect(merged.pricePerLiter == nil)
        b.gpsMeters = 0
        #expect(TripEditing.merge(a, b)?.pricePerLiter == 2)
    }

    @Test func ritMetAlleenStandenVerdwijntNiet() throws {
        var a = trip(from: 0, to: 600, meters: 0)
        a.startOdometer = 100
        a.endOdometer = 150
        let merged = try #require(TripEditing.merge(a, trip(from: 700, to: 900, meters: 5000)))
        #expect(merged.distanceKm == 55)
    }
}

@Suite struct Splitsen {
    private let route = Route(points: [point(0, 52, starts: true), point(600, 52.03), point(1200, 52.04)])

    @Test func verdeeltNaarRouteafstand() throws {
        var whole = trip(from: 0, to: 1200, meters: 4000.3)
        whole.startOdometer = 100
        whole.endOdometer = 104
        let parts = try #require(TripEditing.split(whole, at: t + 600, route: route))
        #expect(parts.first.id == whole.id && parts.second.id != whole.id)
        #expect(parts.first.gpsMeters + parts.second.gpsMeters == whole.gpsMeters)
        #expect(abs(parts.first.gpsMeters - 3000.2) < 1)
        #expect(parts.first.startOdometer == 100 && parts.first.endOdometer == nil)
        #expect(parts.second.startOdometer == nil && parts.second.endOdometer == 104)
        #expect(parts.first.end == Place(latitude: 52.03, longitude: 5) && parts.second.start == parts.first.end)
        #expect(parts.first.endedAt == t + 600 && parts.second.startedAt == t + 600)
    }

    @Test func inEenPauzeVervaltDePauze() throws {
        var whole = trip(from: 0, to: 3000, meters: 10_000)
        let early = Break(start: t + 100, end: t + 200), stop = Break(start: t + 1000, end: t + 2500), late = Break(start: t + 2700, end: t + 2800)
        whole.breaks = [early, stop, late]
        let parts = try #require(TripEditing.split(whole, at: t + 1500, route: Route(points: [])))
        #expect(parts.first.endedAt == stop.start && parts.second.startedAt == stop.end)
        #expect(parts.first.breaks == [early] && parts.second.breaks == [late])
        // Zonder route naar rijtijd: 900 en 400 seconden.
        #expect(abs(parts.first.gpsMeters - 10_000 * 900 / 1300) < 0.001)
        #expect(parts.first.gpsMeters + parts.second.gpsMeters == 10_000)
        #expect(parts.first.end == nil && parts.second.start == nil)
    }

    @Test func alleenMetEenMinuutAanBeideKanten() {
        let whole = trip(from: 0, to: 600, meters: 1000)
        for offset in [-10.0, 0, 59, 541, 600, 700] {
            #expect(TripEditing.split(whole, at: t + offset, route: route) == nil)
        }
        #expect(TripEditing.split(whole, at: t + 60, route: route) != nil)
        var open = whole
        open.endedAt = nil
        #expect(TripEditing.split(open, at: t + 300, route: route) == nil)
        var odometerOnly = trip(from: 0, to: 600, meters: 0)
        odometerOnly.startOdometer = 1
        odometerOnly.endOdometer = 9
        #expect(TripEditing.split(odometerOnly, at: t + 300, route: route) == nil)
    }

    @Test func samenvoegenEnSplitsenHoudtDeAfstand() throws {
        let a = trip(from: 0, to: 600, meters: 1234.567, end: 52.03)
        let b = trip(from: 2400, to: 3000, meters: 7654.321, start: 52.03)
        let merged = try #require(TripEditing.merge(a, b))
        #expect(TripEditing.suggestedSplits(merged) == merged.breaks)
        let parts = try #require(TripEditing.split(merged, at: t + 1000, route: route))
        #expect(parts.first.gpsMeters + parts.second.gpsMeters == merged.gpsMeters)
        #expect(merged.gpsMeters == a.gpsMeters + b.gpsMeters)
        #expect(parts.first.endedAt == a.endedAt && parts.second.startedAt == b.startedAt)
    }

    @Test func voorstellenVanafTwintigMinutenLangsteEerst() {
        var whole = trip(from: 0, to: 9000, meters: 1)
        let short = Break(start: t, end: t + 1199), twenty = Break(start: t + 2000, end: t + 3200), long = Break(start: t + 4000, end: t + 6000)
        whole.breaks = [short, twenty, long]
        #expect(TripEditing.suggestedSplits(whole) == [long, twenty])
    }
}

@Suite struct Routebestanden {
    private let first = [point(0, 52, starts: true), point(10, 52.01)]
    private let second = [point(100, 52.02), point(110, 52.03)]

    @Test func samenvoegenBegintEenNieuwStuk() {
        let text = Route.merged(Route.text(for: second), Route.text(for: first))
        let route = Route(text: text)
        #expect(route.points.map(\.time) == (first + second).map(\.time))
        #expect(route.segments.count == 2)
        #expect(Route.merged("", "") == "")
        #expect(Route(text: Route.merged("", Route.text(for: second))).points.first?.startsSegment == true)
    }

    @Test func knippenGeeftTweeGeldigeBestanden() {
        let route = Route(points: first + second)
        let parts = route.split(at: t + 100)
        #expect(Route(text: parts.first).points == first)
        #expect(Route(text: parts.second).points.map(\.startsSegment) == [true, false])
        // Een toegevoegd stuk blijft leesbaar.
        #expect(Route(text: parts.first + parts.second).points.count == 4)
        #expect(route.split(at: t - 1).first == "")
        #expect(Route(points: []).split(at: t) == ("", ""))
    }
}

@Suite struct ZelfIngevoerdeRitten {
    @Test func adresZonderPlekTeltNietAlsSprong() throws {
        var a = trip(from: 0, to: 600, meters: 8000)
        a.end = Place(latitude: 0, longitude: 0, address: "Voorbeeldstraat 1")
        a.isManual = true
        let b = trip(from: 900, to: 1200, meters: 1000, start: 52)
        let merged = try #require(TripEditing.merge(a, b))
        #expect(merged.gpsMeters == 9000)
        #expect(merged.hasGap && !merged.isManual)
    }

    @Test func oudeRitZonderVeldIsNietZelfIngevoerd() throws {
        var manual = trip(from: 0, to: 600, meters: 8000)
        manual.isManual = true
        #expect(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(manual)).isManual)
        let old = #"{"id":"00000000-0000-0000-0000-000000000001","startedAt":0,"gpsMeters":5}"#
        #expect(try !JSONDecoder().decode(Trip.self, from: Data(old.utf8)).isManual)
    }
}
