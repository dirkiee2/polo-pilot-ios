import Foundation
import Observation
import PoloCore
import Security

@MainActor
@Observable
final class Settings {
    let defaults: UserDefaults

    var reserveKm: Int { didSet { defaults.set(reserveKm, forKey: "reserveKm") } }
    var breakMinutes: Int { didSet { defaults.set(breakMinutes, forKey: "breakMinutes") } }
    var speaks: Bool { didSet { defaults.set(speaks, forKey: "speaks") } }
    var recordsRoute: Bool { didSet { defaults.set(recordsRoute, forKey: "recordsRoute") } }
    var grade: FuelGrade { didSet { defaults.set(grade.rawValue, forKey: "grade") } }
    var askedAlways: Bool { didSet { defaults.set(askedAlways, forKey: "askedAlways") } }
    var detectsDrives: Bool { didSet { defaults.set(detectsDrives, forKey: "detectsDrives") } }
    var lastDriveSuggestion: Date? { didSet { defaults.set(lastDriveSuggestion, forKey: "lastDriveSuggestion") } }
    /// Wanneer de opdrachten voor het laatst echt draaiden, zodat je ziet of de automatisering werkt.
    var lastStartShortcut: Date? { didSet { defaults.set(lastStartShortcut, forKey: "lastStartShortcut") } }
    var lastLeaveShortcut: Date? { didSet { defaults.set(lastLeaveShortcut, forKey: "lastLeaveShortcut") } }
    var checksRDWMonthly: Bool { didSet { defaults.set(checksRDWMonthly, forKey: "checksRDWMonthly") } }
    var garageReminders: Bool { didSet { defaults.set(garageReminders, forKey: "garageReminders") } }
    /// Voor welke kilometerstand en wanneer de onderhoudsmelding is gepland, zodat hij maar één keer komt.
    var kmReminderTarget: Int? { didSet { defaults.set(kmReminderTarget, forKey: "kmReminderTarget") } }
    var kmReminderDate: Date? { didSet { defaults.set(kmReminderDate, forKey: "kmReminderDate") } }
    /// Verstuurde meldingen over de privégrens, als "jaar-grens". Elk hooguit één keer.
    var sentLimitNotices: [String] { didSet { defaults.set(sentLimitNotices, forKey: "sentLimitNotices") } }
    var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    /// De laatst gekozen bestemming bij stations vergelijken, met de naam in `address`. Blijft op deze iPhone.
    var destination: Place? {
        didSet { defaults.set(destination.flatMap { try? JSONEncoder().encode($0) }, forKey: "destination") }
    }
    var tankerkoenigKey: String { didSet { Keychain.save(tankerkoenigKey) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reserveKm = defaults.object(forKey: "reserveKm") as? Int ?? 60
        breakMinutes = defaults.object(forKey: "breakMinutes") as? Int ?? 120
        speaks = defaults.object(forKey: "speaks") as? Bool ?? true
        recordsRoute = defaults.object(forKey: "recordsRoute") as? Bool ?? true
        grade = defaults.string(forKey: "grade").flatMap(FuelGrade.init) ?? .e10
        askedAlways = defaults.bool(forKey: "askedAlways")
        detectsDrives = defaults.bool(forKey: "detectsDrives")
        lastDriveSuggestion = defaults.object(forKey: "lastDriveSuggestion") as? Date
        lastStartShortcut = defaults.object(forKey: "lastStartShortcut") as? Date
        lastLeaveShortcut = defaults.object(forKey: "lastLeaveShortcut") as? Date
        checksRDWMonthly = defaults.bool(forKey: "checksRDWMonthly")
        garageReminders = defaults.bool(forKey: "garageReminders")
        kmReminderTarget = defaults.object(forKey: "kmReminderTarget") as? Int
        kmReminderDate = defaults.object(forKey: "kmReminderDate") as? Date
        sentLimitNotices = defaults.stringArray(forKey: "sentLimitNotices") ?? []
        theme = defaults.string(forKey: "theme").flatMap(AppTheme.init) ?? .dark
        destination = defaults.data(forKey: "destination").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        tankerkoenigKey = Keychain.load() ?? ""
    }

    var plan: TripPlan { TripPlan(reserveKm: Double(reserveKm), breakMinutes: breakMinutes) }
}

private enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "nl.polopilot.app",
         kSecAttrAccount as String: "tankerkoenig"]
    }

    static func save(_ value: String) {
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load() -> String? {
        var item = query
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
