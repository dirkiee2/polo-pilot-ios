import AppIntents
import PoloCore

/// Zet in `TripController.init`. iOS start de app op de achtergrond voor een opdracht, en dan bestaat de controller al.
@MainActor
enum TripRelay {
    static weak var controller: TripController?

    static func require() throws -> TripController {
        guard let controller else { throw TripIntentError.notReady }
        return controller
    }
}

enum TripIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    var localizedStringResource: LocalizedStringResource { "Open Polo Pilot en probeer het opnieuw." }
}

/// `LiveActivityIntent`, zodat de Live Activity kan starten zonder de app te openen.
struct StartTripIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start rit"
    static let description = IntentDescription("Begint een rit, of rijdt verder na Auto verlaten.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = try TripRelay.require()
        controller.logbook.log("opdracht start rit")
        controller.settings.lastStartShortcut = Date()
        let dialog: IntentDialog = switch controller.startAutomatically() {
        case .started: controller.hasLocationAccess ? "Rit gestart." : "Rit gestart, maar zonder locatie. Open Polo Pilot."
        case .resumed: "Je rit loopt weer door."
        case .alreadyRunning: "Er loopt al een rit."
        case .unreadable: "Je gegevens zijn nog niet te lezen. Ontgrendel je iPhone en probeer het opnieuw."
        }
        await controller.settle()
        return .result(dialog: dialog)
    }
}

struct LeaveCarIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Auto verlaten"
    static let description = IntentDescription("Zet de rit op pauze en rondt hem af na 30 minuten stilstand.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = try TripRelay.require()
        controller.logbook.log("opdracht auto verlaten")
        controller.settings.lastLeaveShortcut = Date()
        let left = controller.leaveCar()
        await controller.settle()
        return .result(dialog: left ? "Pauze. Na 30 minuten stilstand is je rit klaar." : "Er loopt geen rit.")
    }
}

struct FinishTripIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Rond rit af"
    static let description = IntentDescription("Rondt de rit nu af, zonder kilometerstand.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = try TripRelay.require()
        controller.logbook.log("opdracht rond rit af")
        guard controller.active != nil else { return .result(dialog: "Er loopt geen rit.") }
        let trip = controller.finishAutomatically()
        await controller.settle()
        guard let trip else { return .result(dialog: "Bewaren lukt niet. Open Polo Pilot.") }
        let distance = trip.distanceKm > 0 ? "\(Dutch.number(trip.distanceKm)) km" : "afstand onbekend"
        return .result(dialog: "Rit bewaard, \(distance).")
    }
}

struct RefuelIntent: AppIntent {
    static let title: LocalizedStringResource = "Getankt"
    static let description = IntentDescription("Opent Polo Pilot om een tankbeurt te noteren.")
    static var supportedModes: IntentModes { .foreground(.immediate) }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try TripRelay.require().showsRefuel = true
        return .result(dialog: "Noteer je tankbeurt.")
    }
}

struct FindCarIntent: AppIntent {
    static let title: LocalizedStringResource = "Waar staat mijn auto?"
    static let description = IntentDescription("Noemt de plek en tijd van je laatste aankomst, met etage en vak.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = try TripRelay.require()
        controller.parking.reload()
        guard let trip = controller.trips.first, let arrived = trip.endedAt else {
            return .result(dialog: "Er is nog geen aankomst bewaard.")
        }
        let address = trip.end?.address ?? "onbekend"
        let time = "\(Dutch.day(arrived)) om \(Dutch.clock(arrived))"
        // Etage en vak horen alleen bij de aankomst waar ze zijn ingevuld.
        let spot = controller.parking.current.flatMap { $0.tripID == trip.id ? $0.spotText : nil }.map { " \($0)." } ?? ""
        let note = controller.active == nil ? "" : " Je rit van nu loopt nog."
        return .result(dialog: "Laatste aankomst: \(time). Adres: \(address).\(spot)\(note)")
    }
}

struct PoloPilotShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartTripIntent(),
                    phrases: ["Start rit met \(.applicationName)", "Start een rit in \(.applicationName)"],
                    shortTitle: "Start rit", systemImageName: "play.fill")
        AppShortcut(intent: LeaveCarIntent(),
                    phrases: ["Auto verlaten met \(.applicationName)", "Ik verlaat de auto in \(.applicationName)"],
                    shortTitle: "Auto verlaten", systemImageName: "figure.walk")
        AppShortcut(intent: FinishTripIntent(),
                    phrases: ["Rond rit af met \(.applicationName)", "Stop mijn rit in \(.applicationName)"],
                    shortTitle: "Rond rit af", systemImageName: "flag.checkered")
        AppShortcut(intent: RefuelIntent(),
                    phrases: ["Getankt in \(.applicationName)", "Ik heb getankt met \(.applicationName)"],
                    shortTitle: "Getankt", systemImageName: "fuelpump.fill")
        AppShortcut(intent: FindCarIntent(),
                    phrases: ["Waar staat mijn auto in \(.applicationName)", "Zoek mijn auto met \(.applicationName)"],
                    shortTitle: "Waar staat mijn auto?", systemImageName: "parkingsign.circle")
    }
}
