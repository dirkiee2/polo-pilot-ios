import Foundation

/// Ritten achteraf samenvoegen en splitsen. De routebestanden gaan apart, met `Route.merged` en `Route.split`.
public enum TripEditing {
    /// Verder uit elkaar dan dit is er gereden zonder opname.
    static let gapMeters = 3000.0
    /// Korter dan dit is geen pauze en ook geen rit.
    static let minimumSeconds: TimeInterval = 60
    static let splitSuggestionSeconds: TimeInterval = 20 * 60
    private static let noteSeparator = "; "

    public static func canMerge(_ a: Trip, _ b: Trip) -> Bool {
        guard a.id != b.id, let endA = a.endedAt, let endB = b.endedAt else { return false }
        return endA <= b.startedAt || endB <= a.startedAt
    }

    public static func merge(_ a: Trip, _ b: Trip) -> Trip? {
        guard canMerge(a, b) else { return nil }
        let (first, last) = a.startedAt <= b.startedAt ? (a, b) : (b, a)
        guard let firstEnd = first.endedAt else { return nil }

        var result = first
        result.endedAt = last.endedAt
        result.endOdometer = last.endOdometer
        result.end = last.end
        result.hasGap = first.hasGap || last.hasGap
        result.needsReview = first.needsReview || last.needsReview
        result.breaks = first.breaks + last.breaks
        if last.startedAt.timeIntervalSince(firstEnd) > minimumSeconds {
            result.breaks.append(Break(start: firstEnd, end: last.startedAt, automatic: true))
        }
        result.breaks.sort { $0.start < $1.start }

        // Zonder beide buitenste standen telt de GPS. Een rit die alleen standen had, zou dan verdwijnen.
        let needsMeters = result.odometerKm == nil
        func meters(_ trip: Trip) -> Double {
            needsMeters && trip.gpsMeters == 0 ? Double(trip.odometerKm ?? 0) * 1000 : trip.gpsMeters
        }
        result.gpsMeters = meters(first) + meters(last)
        // Gemengd met een zelf ingevoerde rit is de afstand niet meer alleen GPS.
        result.isManual = first.isManual && last.isManual
        if first.isManual != last.isManual { result.hasGap = true }
        if let from = first.end, let to = last.start, from.hasLocation, to.hasLocation {
            let jump = distance(from.latitude, from.longitude, to.latitude, to.longitude)
            if jump > gapMeters {
                result.gpsMeters += jump
                result.hasGap = true
            }
        }

        result.purpose = last.distanceKm > first.distanceKm ? last.purpose : first.purpose
        result.note = notes(first.note, last.note)
        let route = notes(first.deviatingRoute ?? "", last.deviatingRoute ?? "")
        result.deviatingRoute = route.isEmpty ? nil : route
        let detours = [first.privateDetourKm, last.privateDetourKm].compactMap { $0 }
        result.privateDetourKm = detours.isEmpty ? nil : detours.reduce(0, +)
        result.consumption = weighted(first.consumption, first.distanceKm, last.consumption, last.distanceKm)
        result.pricePerLiter = weighted(first.pricePerLiter, first.distanceKm, last.pricePerLiter, last.distanceKm)
        return result
    }

    /// `nil` als er niet aan beide kanten een minuut overblijft, of als de rit alleen kilometerstanden heeft:
    /// zonder tussenstand zouden die kilometers verdwijnen.
    /// Knip de route daarna op `second.startedAt`.
    public static func split(_ trip: Trip, at time: Date, route: Route) -> (first: Trip, second: Trip)? {
        guard let endedAt = trip.endedAt, trip.gpsMeters > 0 || (trip.odometerKm ?? 0) == 0 else { return nil }
        let pause = trip.breaks.first { $0.start <= time && time <= $0.end }
        let firstEnd = pause?.start ?? time, secondStart = pause?.end ?? time
        guard firstEnd.timeIntervalSince(trip.startedAt) >= minimumSeconds,
              endedAt.timeIntervalSince(secondStart) >= minimumSeconds else { return nil }

        var first = trip
        first.endedAt = firstEnd
        first.endOdometer = nil
        first.end = place(route, at: firstEnd)
        first.breaks = trip.breaks.filter { $0.end <= firstEnd }.sorted { $0.start < $1.start }

        var second = trip
        second.id = UUID()
        second.startedAt = secondStart
        second.startOdometer = nil
        // Bij welk deel de omrijkilometers horen is onbekend. Ze blijven bij het eerste, zodat ze niet dubbel tellen.
        second.privateDetourKm = nil
        second.start = place(route, at: secondStart)
        second.breaks = trip.breaks.filter { $0.start >= secondStart }.sorted { $0.start < $1.start }

        let share = routeShare(route, at: secondStart, afterPause: pause != nil)
            ?? timeShare(first.drivingSeconds(at: firstEnd), second.drivingSeconds(at: endedAt))
        // Het grootste deel uitrekenen en de rest aftrekken: dan is de som op de laatste decimaal gelijk.
        let larger = trip.gpsMeters * max(share, 1 - share)
        let smaller = trip.gpsMeters - larger
        first.gpsMeters = share >= 0.5 ? larger : smaller
        second.gpsMeters = share >= 0.5 ? smaller : larger
        return (first, second)
    }

    /// Pauzes waarop splitsen voor de hand ligt, de langste eerst.
    public static func suggestedSplits(_ trip: Trip) -> [Break] {
        trip.breaks.filter { $0.seconds >= splitSuggestionSeconds }.sorted { $0.seconds > $1.seconds }
    }

    private static func place(_ route: Route, at date: Date) -> Place? {
        route.point(at: date).map { Place(latitude: $0.latitude, longitude: $0.longitude) }
    }

    /// Het deel van de routeafstand vóór `cut`. `nil` als de route geen afstand heeft.
    private static func routeShare(_ route: Route, at cut: Date, afterPause: Bool) -> Double? {
        var before = 0.0, total = 0.0
        for (from, to) in zip(route.points, route.points.dropFirst()) {
            let length = distance(from.latitude, from.longitude, to.latitude, to.longitude)
            total += length
            if to.time < cut {
                before += length
            } else if from.time < cut, !afterPause {
                // Na een pauze hoort de stap naar het eerste punt bij het tweede deel. Anders verdelen op tijd.
                before += length * cut.timeIntervalSince(from.time) / to.time.timeIntervalSince(from.time)
            }
        }
        return total > 0 ? before / total : nil
    }

    private static func timeShare(_ first: TimeInterval, _ second: TimeInterval) -> Double {
        first + second > 0 ? first / (first + second) : 0.5
    }

    private static func distance(_ latitude: Double, _ longitude: Double, _ toLatitude: Double, _ toLongitude: Double) -> Double {
        func sample(_ latitude: Double, _ longitude: Double) -> GeoSample {
            GeoSample(time: .distantPast, latitude: latitude, longitude: longitude, accuracy: 0, speed: nil)
        }
        return sample(latitude, longitude).meters(to: sample(toLatitude, toLongitude))
    }

    private static func notes(_ first: String, _ second: String) -> String {
        var parts: [String] = []
        for part in [first, second].flatMap({ $0.components(separatedBy: noteSeparator) }) where !part.isEmpty && !parts.contains(part) {
            parts.append(part)
        }
        return parts.joined(separator: noteSeparator)
    }

    /// Gewogen naar afstand. Is één waarde onbekend over echte kilometers, dan is het geheel onbekend.
    private static func weighted(_ first: Double?, _ firstKm: Double, _ second: Double?, _ secondKm: Double) -> Double? {
        switch (first, second) {
        case let (first?, second?):
            firstKm + secondKm > 0 ? (first * firstKm + second * secondKm) / (firstKm + secondKm) : first
        case let (first?, nil): secondKm > 0 ? nil : first
        case let (nil, second?): firstKm > 0 ? nil : second
        case (nil, nil): nil
        }
    }
}

public extension Route {
    /// Twee routebestanden achter elkaar. Tussen beide trekt de kaart geen lijn.
    static func merged(_ a: String, _ b: String) -> String {
        let parts = [Route(text: a).points, Route(text: b).points]
            .filter { !$0.isEmpty }
            .sorted { $0[0].time < $1[0].time }
        return text(for: Route(points: parts.flatMap(startingSegment)).points)
    }

    /// Punten vóór `date` gaan naar het eerste bestand, de rest naar het tweede.
    func split(at date: Date) -> (first: String, second: String) {
        (Self.text(for: Self.startingSegment(points.filter { $0.time < date })),
         Self.text(for: Self.startingSegment(points.filter { $0.time >= date })))
    }

    private static func startingSegment(_ points: [RoutePoint]) -> [RoutePoint] {
        var result = points
        if !result.isEmpty { result[0].startsSegment = true }
        return result
    }
}
