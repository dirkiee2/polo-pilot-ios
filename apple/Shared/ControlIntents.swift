import AppIntents

/// Wat een knop in het Bedieningspaneel in de app opent.
enum ControlAction { case startTrip, refuel, parking }

/// De opdracht draait in het proces van de app. In de widget-extensie blijft de koppeling leeg.
@MainActor
enum ControlRelay {
    static var handler: ((ControlAction) -> Void)?
}

struct StartTripControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Start rit in Polo Pilot"
    static let isDiscoverable = false
    static var supportedModes: IntentModes { .foreground(.immediate) }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlRelay.handler?(.startTrip)
        return .result()
    }
}

struct RefuelControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Getankt in Polo Pilot"
    static let isDiscoverable = false
    static var supportedModes: IntentModes { .foreground(.immediate) }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlRelay.handler?(.refuel)
        return .result()
    }
}

struct ParkingControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Parkeerplek in Polo Pilot"
    static let isDiscoverable = false
    static var supportedModes: IntentModes { .foreground(.immediate) }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlRelay.handler?(.parking)
        return .result()
    }
}
