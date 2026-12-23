import Foundation

/// Waar de auto geparkeerd staat. Tijdelijk: een nieuwe rit maakt dit leeg.
public struct Parking: Codable, Equatable, Sendable {
    public var place: Place
    public var parkedAt: Date
    public var level: String?
    public var spot: String?
    public var note: String?
    /// Bestandsnaam van de foto, naast `parkeren.json`.
    public var photoFile: String?
    public var expiresAt: Date?
    public var tripID: UUID?

    public init(place: Place, parkedAt: Date, level: String? = nil, spot: String? = nil, note: String? = nil,
                photoFile: String? = nil, expiresAt: Date? = nil, tripID: UUID? = nil) {
        self.place = place
        self.parkedAt = parkedAt
        self.level = level
        self.spot = spot
        self.note = note
        self.photoFile = photoFile
        self.expiresAt = expiresAt
        self.tripID = tripID
    }

    /// Bij een aankomst met een plek op de kaart. Anders is er niets te onthouden.
    public init?(trip: Trip) {
        guard let place = trip.end, place.hasLocation, let arrived = trip.endedAt else { return nil }
        self.init(place: place, parkedAt: arrived, tripID: trip.id)
    }

    /// Bijvoorbeeld "Etage 2, vak 14".
    public var spotText: String? {
        let parts = [level.flatMap { Self.labeled("Etage", $0) }, spot.flatMap { Self.labeled("vak", $0) }].compactMap { $0 }
        guard let first = parts.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
    }

    private static func labeled(_ label: String, _ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        // Wie zelf al "Etage -1" typt, krijgt het woord niet dubbel.
        return text.lowercased().hasPrefix(label.lowercased()) ? text : "\(label) \(text)"
    }

    public func timeLeftText(at now: Date) -> String? {
        guard let expiresAt else { return nil }
        let left = expiresAt.timeIntervalSince(now)
        return left > 0 ? "Nog \(Dutch.duration(left.rounded(.up) + 59))" : "Parkeertijd voorbij"
    }

    public struct Reminder: Equatable, Sendable {
        public var id: String
        public var date: Date
        public var title: String
        public var body: String
    }

    public static let reminderIDs = ["parkeren-vooraf", "parkeren-op-tijd"]

    /// Een kwartier vooraf en op tijd, alleen wat nog in de toekomst ligt.
    public func reminders(after now: Date) -> [Reminder] {
        guard let expiresAt else { return [] }
        let until = Dutch.clock(expiresAt)
        return [
            Reminder(id: Self.reminderIDs[0], date: expiresAt.addingTimeInterval(-15 * 60),
                     title: "Nog 15 minuten parkeren", body: "Je parkeertijd loopt af om \(until)."),
            Reminder(id: Self.reminderIDs[1], date: expiresAt, title: "Parkeertijd voorbij", body: "Je parkeertijd liep tot \(until)."),
        ].filter { $0.date > now }
    }
}
