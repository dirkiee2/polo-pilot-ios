import ActivityKit
import AppIntents
import Foundation
import PoloCore

struct TripAttributes: ActivityAttributes, Sendable {
    typealias ContentState = TripStatus
    var tripID: UUID
    /// iOS beëindigt een Live Activity na 8 uur. Dit tijdstip bepaalt wanneer verversen nodig is.
    var shownAt: Date
}

/// Wat de widget toont als er geen rit loopt.
struct LastTrip: Codable, Equatable, Sendable {
    var km: Double
    var endedAt: Date
}

/// Nieuwe velden zijn altijd optioneel, zodat een oude stand leesbaar blijft.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    var status: TripStatus?
    var last: LastTrip?
    var car: WidgetCar?
    /// `AppTheme` van de app, voor de widgets op het beginscherm.
    var theme: String?
}

enum SharedStore {
    static let group = "group.nl.polopilot.app"
    static let widgetKind = "PoloPilotWidget"
    static let carWidgetKind = "PoloPilotCarWidget"
    private static let key = "widgetSnapshot"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: group) }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: key)
    }

    static func load() -> WidgetSnapshot {
        guard let data = defaults?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
        return snapshot
    }
}

/// iOS voert de knop uit in het proces van de app. In de widget-extensie blijft de koppeling leeg.
@MainActor
enum BreakRelay {
    /// Pauzeert (`true`) of rijdt verder (`false`). Geeft `false` terug als er geen rit loopt.
    static var handler: ((Bool) async -> Bool)?
}

enum BreakIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noTrip
    var localizedStringResource: LocalizedStringResource { "Er loopt geen rit. Open Polo Pilot om te starten." }
}

struct SetBreakIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pauze of verder rijden"
    static let description = IntentDescription("Zet de lopende rit op pauze of rijdt verder.")

    @Parameter(title: "Pauze") var paused: Bool

    init() {}
    init(paused: Bool) { self.paused = paused }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard await BreakRelay.handler?(paused) == true else { throw BreakIntentError.noTrip }
        return .result()
    }
}
