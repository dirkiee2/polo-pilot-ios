import Foundation

/// Een verwijderde rit in de prullenbak. Het routebestand blijft zolang staan.
public struct DeletedTrip: Codable, Equatable, Identifiable, Sendable {
    public static let keepDays = 30

    public var trip: Trip
    public var deletedAt: Date
    public var id: UUID { trip.id }

    public init(trip: Trip, deletedAt: Date) {
        self.trip = trip
        self.deletedAt = deletedAt
    }

    private var expiresAt: Date { deletedAt.addingTimeInterval(Double(Self.keepDays) * 86_400) }

    public func isExpired(now: Date) -> Bool { now >= expiresAt }

    /// Begonnen dagen tellen mee: op de laatste dag staat er nog 1.
    public func daysLeft(now: Date) -> Int { max(0, Int((expiresAt.timeIntervalSince(now) / 86_400).rounded(.up))) }
}
