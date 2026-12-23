import Foundation

/// Een TestFlight-build werkt 90 dagen.
public enum TestBuild {
    static let validDays = 90

    /// Hele dagen die de build nog werkt, nooit onder nul. `nil` zonder geldige bouwdatum (`yyyy-MM-dd`).
    public static func daysLeft(buildDate: String, now: Date) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let parts = buildDate.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [4, 2, 2], let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        let components = DateComponents(calendar: calendar, year: year, month: month, day: day)
        guard components.isValidDate, let built = calendar.date(from: components),
              let age = calendar.dateComponents([.day], from: built, to: calendar.startOfDay(for: now)).day else { return nil }
        return max(0, validDays - age)
    }
}
