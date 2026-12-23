import Foundation

/// Momentopname voor CarPlay, het toegangsscherm en de widget.
public struct TripStatus: Codable, Hashable, Sendable {
    public enum Alert: String, Codable, Hashable, Sendable { case lowRange, stopTooFar, breakDue }

    public var startedAt: Date
    public var pausedAt: Date?
    public var km: Int
    public var breakDueAt: Date
    public var rangeKm: Int?
    public var stopKm: Int?
    public var stopName: String?
    public var alert: Alert?
    public var updatedAt: Date

    public init(_ active: ActiveTrip, at now: Date) {
        startedAt = active.trip.startedAt
        pausedAt = active.pausedAt
        km = Int(active.trip.gpsMeters / 1000)
        breakDueAt = active.breakDueAt
        // Naar beneden afronden: liever een kilometer te weinig dan te veel beloven.
        rangeKm = active.rangeKm.map { max(0, Int($0)) }
        stopKm = active.stopKm.map { Int($0.rounded(.up)) }
        stopName = active.stopName
        updatedAt = now
        if let range = active.rangeKm, range <= active.plan.reserveKm {
            alert = .lowRange
        } else if let margin = active.marginKm, StopCheck.isTooFar(margin: margin) {
            alert = .stopTooFar
        } else if active.pausedAt == nil, now >= active.breakDueAt {
            alert = .breakDue
        }
    }

    public var isPaused: Bool { pausedAt != nil }

    /// Eén hoofdboodschap. De tekst draagt de betekenis, kleur ondersteunt alleen.
    public func headline(timeZone: TimeZone = .current) -> String {
        if let pausedAt { return "Pauze sinds \(Dutch.clock(pausedAt, timeZone: timeZone))" }
        switch alert {
        case .lowRange: return "Bereik laag, ga tanken"
        case .stopTooFar: return "Kies eerdere stop"
        case .breakDue: return "Tijd voor een pauze"
        case nil: return "Pauze om \(Dutch.clock(breakDueAt, timeZone: timeZone))"
        }
    }

    public var kmText: String { "\(Dutch.number(Double(km))) km" }
    public var rangeText: String? { rangeKm.map { "±\(Dutch.number(Double($0))) km" } }

    /// Verandert alleen als er iets zichtbaars wijzigt. Houdt het aantal verversingen laag.
    public var signature: String {
        "\(km)|\(rangeKm ?? -1)|\(alert?.rawValue ?? "")|\(isPaused)|\(breakDueAt.timeIntervalSince1970)|\(stopKm ?? -1)|\(stopName ?? "")"
    }
}
