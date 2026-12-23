import Foundation

public extension Route {
    /// De lijn voor een minikaart: per aaneengesloten stuk alleen de punten die de vorm bepalen (Douglas-Peucker).
    /// Zonder eigen grens volgt de afwijking uit de grootte van de route: een duizendste is op een kleine kaart niet te zien.
    func simplifiedSegments(toleranceMeters: Double? = nil) -> [[RoutePoint]] {
        let tolerance = toleranceMeters ?? max(5, extentMeters / 1000)
        return segments.map { Self.simplified($0, tolerance: tolerance) }
    }

    /// De grootste maat van de rechthoek om de route, in meters.
    private var extentMeters: Double {
        guard let first = points.first else { return 0 }
        var low = (lat: first.latitude, lon: first.longitude), high = low
        for point in points {
            low = (min(low.lat, point.latitude), min(low.lon, point.longitude))
            high = (max(high.lat, point.latitude), max(high.lon, point.longitude))
        }
        return max(high.lat - low.lat, (high.lon - low.lon) * cos(first.latitude * .pi / 180)) * 111_320
    }

    private static func simplified(_ points: [RoutePoint], tolerance: Double) -> [RoutePoint] {
        guard points.count > 2 else { return points }
        // Plat vlak in meters. Over de afstand van één stuk is dat ruim nauwkeurig genoeg.
        let scale = cos(points[0].latitude * .pi / 180)
        let flat = points.map { (x: $0.longitude * scale * 111_320, y: $0.latitude * 111_320) }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        // Met een eigen stapel, want een dag rijden is te diep voor recursie.
        var ranges = [(0, points.count - 1)]
        while let (from, to) = ranges.popLast() {
            guard to - from > 1 else { continue }
            let a = flat[from], b = flat[to]
            let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
            var farthest = from, distance = 0.0
            for index in (from + 1)..<to {
                let p = flat[index]
                // Afstand tot het lijnstuk, niet tot de oneindige lijn: heen en terug over dezelfde weg blijft zo staan.
                let part = length > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0
                let away = hypot(p.x - a.x - part * dx, p.y - a.y - part * dy)
                if away > distance { (farthest, distance) = (index, away) }
            }
            guard distance > tolerance else { continue }
            keep[farthest] = true
            ranges.append((from, farthest))
            ranges.append((farthest, to))
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }
}
