import Foundation

/// Eén punt van de gereden route.
public struct RoutePoint: Codable, Equatable, Sendable {
    public var time: Date
    public var latitude: Double
    public var longitude: Double
    /// Meter per seconde.
    public var speed: Double?
    /// Tussen het vorige punt en dit punt viel de GPS uit. De kaart trekt daar geen lijn.
    public var startsSegment: Bool
    /// Meter boven zeeniveau. Onbekend bij oudere routes en zonder geldige hoogtemeting.
    public var altitude: Double?

    public init(time: Date, latitude: Double, longitude: Double, speed: Double?, startsSegment: Bool = false, altitude: Double? = nil) {
        self.time = time
        self.latitude = latitude
        self.longitude = longitude
        self.speed = speed
        self.startsSegment = startsSegment
        self.altitude = altitude
    }
}

/// De route van één rit. Het bestand groeit per regel, zodat een lange rit nooit in zijn geheel herschreven wordt.
public struct Route: Equatable, Sendable {
    public private(set) var points: [RoutePoint]

    public init(points: [RoutePoint]) {
        // Na een crash kan een stukje dubbel zijn opgeslagen. Oplopende tijd haalt dat eruit.
        var last = Date.distantPast
        self.points = points.filter {
            guard $0.time > last else { return false }
            last = $0.time
            return true
        }
    }

    /// Leest wat leesbaar is. Een half weggeschreven regel kost hooguit één punt.
    public init(text: String) {
        self.init(points: text.split(whereSeparator: \.isNewline).compactMap(Self.point))
    }

    /// Elke regel begint met een regeleinde, dus een afgebroken regel beschadigt de volgende niet.
    public static func text(for points: [RoutePoint]) -> String {
        points.map { point in
            let speed = point.speed.map { fixed($0, 1) } ?? ""
            // Het zesde veld staat er alleen als de hoogte bekend is, in hele meters.
            let altitude = point.altitude.map { "," + fixed($0, 0) } ?? ""
            return "\n" + [fixed(point.time.timeIntervalSince1970, 1), fixed(point.latitude, 5), fixed(point.longitude, 5),
                           speed, point.startsSegment ? "1" : "0"].joined(separator: ",") + altitude
        }.joined()
    }

    public var isEmpty: Bool { points.count < 2 }

    /// Aaneengesloten stukken, gescheiden waar de GPS uitviel.
    public var segments: [[RoutePoint]] {
        var result: [[RoutePoint]] = []
        for point in points {
            if result.isEmpty || point.startsSegment { result.append([point]) } else { result[result.count - 1].append(point) }
        }
        return result.filter { $0.count > 1 }
    }

    /// Hoogste snelheid in km/u die drie punten achter elkaar is gehaald. Eén uitschieter van de GPS telt dus niet.
    public var topSpeed: Double? {
        let speeds = points.compactMap(\.speed)
        guard speeds.count >= 3 else { return nil }
        return (2..<speeds.count).map { min(speeds[$0], speeds[$0 - 1], speeds[$0 - 2]) }.max().map { $0 * 3.6 }
    }

    /// Het punt dat in tijd het dichtst bij `date` ligt, bijvoorbeeld de plek van een pauze.
    /// Buiten de opgenomen tijd is de plek onbekend.
    public func point(at date: Date) -> RoutePoint? {
        guard let first = points.first, let last = points.last,
              date >= first.time.addingTimeInterval(-300), date <= last.time.addingTimeInterval(1800) else { return nil }
        return points.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
    }

    private static func point(_ line: Substring) -> RoutePoint? {
        let fields = line.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 5 || fields.count == 6, let time = Double(fields[0]), let latitude = Double(fields[1]), let longitude = Double(fields[2]),
              (-90...90).contains(latitude), (-180...180).contains(longitude), fields[4] == "0" || fields[4] == "1" else { return nil }
        return RoutePoint(time: Date(timeIntervalSince1970: time), latitude: latitude, longitude: longitude,
                          speed: Double(fields[3]), startsSegment: fields[4] == "1",
                          altitude: fields.count == 6 ? Double(fields[5]) : nil)
    }

    private static func fixed(_ value: Double, _ decimals: Int) -> String {
        String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
