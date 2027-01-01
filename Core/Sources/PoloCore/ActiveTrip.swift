import Foundation

public struct GeoSample: Codable, Equatable, Sendable {
    public var time: Date
    public var latitude: Double
    public var longitude: Double
    /// Horizontale onzekerheid in meters. Negatief betekent ongeldig.
    public var accuracy: Double
    /// Meter per seconde, of `nil` als de telefoon de snelheid niet kent.
    public var speed: Double?
    /// Meter boven zeeniveau, of `nil` als de hoogtemeting ongeldig is.
    public var altitude: Double?

    public init(time: Date, latitude: Double, longitude: Double, accuracy: Double, speed: Double?, altitude: Double? = nil) {
        self.time = time
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.speed = speed
        self.altitude = altitude
    }

    public func meters(to other: GeoSample) -> Double {
        let rad = Double.pi / 180
        let dLat = (other.latitude - latitude) * rad
        let dLon = (other.longitude - longitude) * rad
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(latitude * rad) * cos(other.latitude * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, a.squareRoot()))
    }

    var isUsable: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude) && (0...65).contains(accuracy)
    }
}

public struct TripPlan: Codable, Equatable, Sendable {
    public var reserveKm: Double
    public var breakMinutes: Int

    public init(reserveKm: Double = 60, breakMinutes: Int = 120) {
        self.reserveKm = reserveKm
        self.breakMinutes = breakMinutes
    }
}

/// Een waarde van het dashboard of de navigatie, met de afstand waarop die is ingevuld.
public struct Reading: Codable, Equatable, Sendable {
    public var km: Double
    public var atMeters: Double
    public var time: Date
}

public enum TripEvent: Equatable, Sendable {
    case breakDue(drivenMinutes: Int)
    case lowRange(km: Int)
    case automaticBreak(minutes: Int)
    case automaticResume
    case stillParked
    /// De auto is verlaten en staat lang genoeg stil: de rit kan worden afgerond.
    case finishDue
}

/// Een lopende rit. Alle regels staan hier, zodat ze zonder telefoon te testen zijn.
public struct ActiveTrip: Codable, Equatable, Sendable {
    public static let autoBreakSeconds: TimeInterval = 15 * 60
    public static let parkedReminderSeconds: TimeInterval = 45 * 60
    public static let abandonSeconds: TimeInterval = 4 * 3600
    /// Zo lang stil na *Auto verlaten* en de rit is klaar. Korter knipt een tankstop de rit in tweeën.
    public static let finishSeconds: TimeInterval = 30 * 60
    /// Korter weg dan dit is een haperende verbinding, geen pauze.
    static let flickerSeconds: TimeInterval = 60
    static let rollOutSeconds: TimeInterval = 3 * 60
    static let routeInterval: TimeInterval = 4
    static let reminderInterval: TimeInterval = 30 * 60
    /// 8 m/s is zo'n 30 km/u. Zo hard parkeert niemand.
    static let drivingSpeed = 8.0
    /// Liep de opname zo lang door na het laatste punt, dan is de stilstand gezien.
    static let witnessSeconds: TimeInterval = 2 * 60

    public var trip: Trip
    public private(set) var plan: TripPlan
    public private(set) var range: Reading?
    public private(set) var stop: Reading?
    public private(set) var stopName: String?
    public private(set) var pausedAt: Date?
    /// Begin van dit stuk zonder pauze.
    public private(set) var legStartedAt: Date
    /// Laatste punt waarop de auto aantoonbaar bewoog.
    public private(set) var anchor: GeoSample?
    private var breakReminders = 0
    private var lowRangeReported = false
    private var parkedReported = false
    /// Routepunten die nog naar het routebestand moeten. Optioneel, zodat een rit uit build 2 leesbaar blijft.
    private var pendingRoute: [RoutePoint]?
    private var lastRouteTime: Date?
    /// Optioneel, zodat een rit uit build 3 en 4 leesbaar blijft.
    private var parkedFinish: Bool?
    /// Het bereik komt van de app en niet van het dashboard. Optioneel, net als hierboven.
    private var estimatedRange: Bool?
    /// Tot wanneer de opname na het laatste punt aantoonbaar doorliep, zonder onderbreking. Leeg: alleen tot dat punt.
    private var aliveUntil: Date?

    public init(trip: Trip, plan: TripPlan) {
        self.trip = trip
        self.plan = plan
        legStartedAt = trip.startedAt
    }

    // MARK: - Invoer

    public mutating func setRange(km: Double, at now: Date, estimated: Bool = false) {
        range = Reading(km: km, atMeters: trip.gpsMeters, time: now)
        estimatedRange = estimated ? true : nil
        // Het scherm toont een te laag bereik direct bij het invullen. Een extra melding is dan dubbel.
        // Een schatting heeft niemand zelf gezien, dus die waarschuwt wel.
        if !estimated { lowRangeReported = km <= plan.reserveKm } else {
            // Nul betekent eerder een vergeten tankbeurt dan een lege tank. Dat is geen melding waard.
            // Een verse schatting kan rond de reserve schommelen. Gemeld blijft gemeld tot ruim erboven.
            lowRangeReported = km <= 0 || lowRangeReported && km <= plan.reserveKm + 15
        }
    }

    public mutating func clearRange() {
        range = nil
        estimatedRange = nil
    }

    public var rangeIsEstimate: Bool { range != nil && estimatedRange == true }

    public mutating func setStop(km: Double?, name: String?, at now: Date) {
        stop = km.map { Reading(km: $0, atMeters: trip.gpsMeters, time: now) }
        stopName = km == nil ? nil : name
    }

    public mutating func setPlan(_ new: TripPlan, at now: Date) {
        guard new != plan else { return }
        plan = new
        breakReminders = remindersDue(at: now)
        lowRangeReported = rangeKm.map { $0 <= new.reserveKm } ?? false
    }

    public mutating func pause(at now: Date) {
        guard pausedAt == nil else { return }
        pausedAt = max(now, legStartedAt)
        parkedReported = false
    }

    public var finishesWhenParked: Bool { parkedFinish ?? false }

    /// De telefoon verliest de auto: eerst pauze. Pas na lang stilstaan volgt `finishDue`.
    public mutating func leaveCar(at now: Date) {
        pause(at: arrival(at: now))
        parkedFinish = true
    }

    /// De auto is weer verbonden na `leaveCar`. Een pauze die de bestuurder zelf begon, blijft staan.
    public mutating func returnToCar(at now: Date) {
        guard finishesWhenParked, let start = pausedAt else { return }
        guard now.timeIntervalSince(start) < Self.flickerSeconds else { return resume(at: now) }
        pausedAt = nil
        parkedFinish = nil
    }

    /// Klaar na 4 uur zonder beweging, en na *Auto verlaten* al na 30 minuten.
    public func isFinishDue(at now: Date) -> Bool {
        let still = stillSeconds(at: now)
        return still >= Self.abandonSeconds || finishesWhenParked && pausedAt != nil && still >= Self.finishSeconds
    }

    /// Tijd zonder beweging. Anders dan `idleSeconds` telt dit ook als er nooit een GPS-meting was.
    public func stillSeconds(at now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince([pausedAt, anchor?.time].compactMap { $0 }.reduce(legStartedAt, max)))
    }

    public mutating func resume(at now: Date) {
        guard let start = pausedAt else { return }
        parkedFinish = nil
        let end = max(now, start)
        trip.breaks.append(Break(start: start, end: end))
        pausedAt = nil
        anchor?.time = end
        aliveUntil = nil
        startLeg(at: end)
    }

    /// Sluit de rit af op het moment dat de auto stil kwam te staan.
    public func finished(at now: Date) -> Trip {
        var result = trip
        result.endedAt = arrival(at: now)
        if arrivalIsUnknown(at: now) {
            // Het laatste punt was onderweg, niet de aankomst.
            result.endMissing = true
            result.hasGap = true
        } else if result.end == nil, let anchor {
            result.end = Place(latitude: anchor.latitude, longitude: anchor.longitude)
        }
        return result
    }

    public func arrival(at now: Date) -> Date {
        // Na *Auto verlaten* kan de auto nog even naar de parkeerplek zijn gerold.
        if let pausedAt { return finishesWhenParked ? max(pausedAt, anchor?.time ?? pausedAt) : pausedAt }
        if let anchor, now.timeIntervalSince(anchor.time) >= 10 * 60 { return max(anchor.time, trip.startedAt) }
        // Zonder enige meting en uren later is alleen het begin van dit stuk bekend.
        if anchor == nil, stillSeconds(at: now) >= Self.abandonSeconds { return legStartedAt }
        return max(now, trip.startedAt)
    }

    /// De opname stopte tijdens het rijden (app gesloten, telefoon leeg), of er is urenlang niets opgenomen.
    private func arrivalIsUnknown(at now: Date) -> Bool {
        guard pausedAt == nil else { return false }
        guard let anchor else { return stillSeconds(at: now) >= Self.abandonSeconds }
        let witnessed = aliveUntil.map { $0.timeIntervalSince(anchor.time) >= Self.witnessSeconds } ?? false
        return !witnessed && now.timeIntervalSince(anchor.time) >= 10 * 60 && (anchor.speed ?? 0) >= Self.drivingSpeed
    }

    // MARK: - GPS

    public mutating func receive(_ samples: [GeoSample], now: Date) -> [TripEvent] {
        var events: [TripEvent] = []
        for sample in samples.sorted(by: { $0.time < $1.time }) {
            guard sample.isUsable, sample.time >= trip.startedAt.addingTimeInterval(-5),
                  sample.time <= now.addingTimeInterval(5) else { continue }
            // Was de rit al klaar om af te ronden, dan hoort deze beweging er niet meer bij.
            if isFinishDue(at: sample.time) { break }
            guard let last = anchor else {
                move(to: sample)
                record(sample)
                if trip.start == nil { trip.start = Place(latitude: sample.latitude, longitude: sample.longitude) }
                continue
            }
            let elapsed = sample.time.timeIntervalSince(last.time)
            let distance = last.meters(to: sample)
            guard elapsed > 0 else { continue }
            let isGap = elapsed >= 180 && distance >= 3000

            if let pausedAt {
                // Wie op de afrit al op Pauze drukt, rijdt nog even door naar de parkeerplaats.
                if sample.time.timeIntervalSince(pausedAt) < Self.rollOutSeconds {
                    guard distance >= max(20, sample.accuracy), (sample.speed ?? 0) >= 2, distance / elapsed <= 70 else { continue }
                    count(distance, at: sample.time)
                    move(to: sample)
                    record(sample)
                    continue
                }
                // Alleen echt wegrijden hervat de rit. Een wandelingetje of GPS-ruis niet.
                guard (sample.speed ?? 0) >= 5, distance >= 300, distance / elapsed <= 70 else { continue }
                resume(at: sample.time)
                events.append(.automaticResume)
                count(distance, at: sample.time)
                move(to: sample)
                record(sample, afterGap: isGap)
                continue
            }

            // Ruis bij stilstand telt niet mee. Het ankerpunt blijft staan, dus langzaam rijden gaat niet verloren.
            guard distance >= max(20, sample.accuracy), (sample.speed ?? .infinity) >= 2,
                  distance / elapsed <= 70 else {
                // Een stilstaande meting vlak bij het laatste punt: de auto staat en de opname loopt.
                if let speed = sample.speed, speed < 2, distance < 200 {
                    aliveUntil = max(sample.time, last.time.addingTimeInterval(Self.witnessSeconds))
                }
                continue
            }

            if elapsed >= Self.autoBreakSeconds, distance < 1000 {
                trip.breaks.append(Break(start: last.time, end: sample.time, automatic: true))
                startLeg(at: sample.time)
                events.append(.automaticBreak(minutes: Int(elapsed / 60)))
            } else if isGap {
                trip.hasGap = true
            }
            count(distance, at: sample.time)
            move(to: sample)
            record(sample, afterGap: isGap)
            parkedReported = false
        }
        return events + check(at: now)
    }

    /// Geeft de nieuwe routepunten één keer af. Met `closing` hoort het laatste punt van de rit erbij.
    public mutating func takeRoute(closing: Bool = false) -> [RoutePoint] {
        if closing, let anchor, anchor.time > (lastRouteTime ?? .distantPast) { append(anchor, afterGap: false) }
        defer { pendingRoute = nil }
        return pendingRoute ?? []
    }

    /// Gooit nieuwe punten weg als de route niet bewaard wordt. Een later punt begint dan een nieuw stuk.
    public mutating func skipRoute() {
        pendingRoute = nil
        lastRouteTime = nil
    }

    /// Telt de afstand en houdt bij wanneer die was gereden. Doorrijden verschuift de laatste stap,
    /// tot die vijf minuten na de vorige ligt. Na een stop blijft het einde ervoor staan.
    private mutating func count(_ distance: Double, at time: Date) {
        trip.gpsMeters += distance
        let seconds = max(0, Int(time.timeIntervalSince(trip.startedAt).rounded()))
        var marks = trip.progress ?? []
        if marks.count >= 2 {
            let last = marks[marks.count - 2], before = marks.count >= 4 ? marks[marks.count - 4] : 0
            if seconds - last < 120, last - before < 300 { marks.removeLast(2) }
        }
        trip.progress = marks + [seconds, Int(trip.gpsMeters.rounded())]
    }

    private mutating func move(to sample: GeoSample) {
        anchor = sample
        aliveUntil = nil
    }

    /// Een punt per vier seconden is op de kaart vloeiend en houdt een dag rijden onder een halve megabyte.
    private mutating func record(_ sample: GeoSample, afterGap: Bool = false) {
        if !afterGap, let lastRouteTime, sample.time.timeIntervalSince(lastRouteTime) < Self.routeInterval { return }
        append(sample, afterGap: afterGap)
    }

    private mutating func append(_ sample: GeoSample, afterGap: Bool) {
        let starts = afterGap || lastRouteTime == nil
        lastRouteTime = sample.time
        pendingRoute = (pendingRoute ?? []) + [RoutePoint(time: sample.time, latitude: sample.latitude, longitude: sample.longitude,
                                                          speed: sample.speed, startsSegment: starts, altitude: sample.altitude)]
    }

    /// Controleert de tijdgebonden meldingen. Mag zo vaak als nodig worden aangeroepen.
    public mutating func check(at now: Date) -> [TripEvent] {
        // Alleen een ononderbroken klok telt. Na een herstart blijft het gat zichtbaar.
        if let anchor {
            let seen = max(aliveUntil ?? anchor.time, anchor.time)
            if now > seen, now.timeIntervalSince(seen) <= 90 { aliveUntil = now }
        }
        if isFinishDue(at: now) { return [.finishDue] }
        var events: [TripEvent] = []
        if idleSeconds(at: now) >= Self.parkedReminderSeconds, !parkedReported {
            parkedReported = true
            events.append(.stillParked)
        }
        guard pausedAt == nil else { return events }
        let due = remindersDue(at: now)
        if due > breakReminders {
            breakReminders = due
            // Wie al een kwartier stilstaat heeft geen aansporing nodig.
            if idleSeconds(at: now) < Self.autoBreakSeconds {
                events.append(.breakDue(drivenMinutes: Int(now.timeIntervalSince(legStartedAt) / 60)))
            }
        }
        if let rangeKm, rangeKm <= plan.reserveKm, !lowRangeReported {
            lowRangeReported = true
            events.append(.lowRange(km: max(0, Int(rangeKm))))
        }
        return events
    }

    // MARK: - Afgeleide waarden

    public var breakDueAt: Date { legStartedAt.addingTimeInterval(Double(plan.breakMinutes) * 60) }

    public var rangeKm: Double? { range.map(remaining) }

    /// Wat er nog tot de stop te rijden is. `nil` zodra de stop voorbij is.
    public var stopKm: Double? {
        guard let left = stop.map(remaining), left > 0 else { return nil }
        return left
    }

    public var marginKm: Double? {
        guard let rangeKm, let stopKm else { return nil }
        return StopCheck.margin(rangeKm: rangeKm, stopKm: stopKm, reserveKm: plan.reserveKm)
    }

    /// Tijd sinds de auto voor het laatst bewoog. Zonder enige GPS-meting is dat onbekend en dus nul.
    public func idleSeconds(at now: Date) -> TimeInterval {
        guard let since = pausedAt ?? anchor?.time else { return 0 }
        return max(0, now.timeIntervalSince(since))
    }

    private func remaining(_ reading: Reading) -> Double {
        reading.km - (trip.gpsMeters - reading.atMeters) / 1000
    }

    private func remindersDue(at now: Date) -> Int {
        let late = now.timeIntervalSince(breakDueAt)
        return late < 0 ? 0 : 1 + Int(late / Self.reminderInterval)
    }

    private mutating func startLeg(at time: Date) {
        legStartedAt = time
        breakReminders = 0
        parkedReported = false
    }
}
