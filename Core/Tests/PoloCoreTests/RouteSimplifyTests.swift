import Foundation
import Testing
@testable import PoloCore

private func point(_ second: Int, _ latitude: Double, _ longitude: Double, new: Bool = false) -> RoutePoint {
    RoutePoint(time: Date(timeIntervalSince1970: Double(second)), latitude: latitude, longitude: longitude, speed: nil, startsSegment: new)
}

@Suite struct RouteSimplifyTests {
    @Test func rechteLijnHoudtAlleenDeEinden() {
        let route = Route(points: (0..<100).map { point($0, 50 + Double($0) * 0.001, 8) })
        let lines = route.simplifiedSegments()
        #expect(lines.map(\.count) == [2])
        #expect(lines[0].first == route.points.first)
        #expect(lines[0].last == route.points.last)
    }

    @Test func bochtBlijftStaan() {
        let route = Route(points: (0...10).map { point($0, 50 + Double($0) * 0.001, 8) }
                          + (11...20).map { point($0, 50.01, 8 + Double($0 - 10) * 0.001) })
        #expect(route.simplifiedSegments()[0].map(\.time.timeIntervalSince1970) == [0, 10, 20])
    }

    @Test func heenEnTerugBlijftZichtbaar() {
        let route = Route(points: [point(0, 50, 8), point(1, 50.01, 8), point(2, 50.001, 8)])
        #expect(route.simplifiedSegments()[0].count == 3)
    }

    @Test func gatInDeGpsBlijftEenGat() {
        let route = Route(points: [point(0, 50, 8), point(1, 50.001, 8), point(2, 50.01, 8, new: true), point(3, 50.011, 8)])
        #expect(route.simplifiedSegments().map(\.count) == [2, 2])
    }

    @Test func legeRoute() {
        #expect(Route(points: []).simplifiedSegments().isEmpty)
    }
}
