import CarPlay
import PoloCore

/// Het scherm in CarPlay (categorie driving task): de rit en een paar grote knoppen.
/// Nog niet in gebruik. Zonder toestemming van Apple staat er geen CarPlay-scene in de app, zie docs/carplay.md.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interface: CPInterfaceController?
    private var screen: CPInformationTemplate?
    private var refreshing: Task<Void, Never>?
    /// Wat er nu staat, zodat er alleen bij een verandering wordt ververst.
    private var shown = ""

    private var controller: TripController? { TripRelay.controller }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        interface = interfaceController
        let template = CPInformationTemplate(title: "Polo Pilot", layout: .leading, items: [], actions: [])
        screen = template
        shown = ""
        refresh()
        interfaceController.setRootTemplate(template, animated: false, completion: nil)
        refreshing?.cancel()
        refreshing = Task { [weak self] in
            while !Task.isCancelled {
                // Apple staat voor deze categorie hooguit eens per 10 seconden verversen toe.
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        refreshing?.cancel()
        refreshing = nil
        interface = nil
        screen = nil
    }

    private func refresh() {
        let rows = rows()
        let buttons = buttons()
        let new = (rows.map { $0.0 + $0.1 } + buttons.map { $0.title }).joined(separator: "|")
        guard new != shown else { return }
        shown = new
        screen?.items = rows.map { CPInformationItem(title: $0.0, detail: $0.1) }
        screen?.actions = buttons
    }

    private func rows() -> [(String, String)] {
        guard let controller else { return [("Rit", "Nog niet klaar")] }
        if let status = controller.status {
            return [("Nu", status.headline()),
                    ("Afstand", status.kmText),
                    ("Onderweg", Dutch.duration(Date().timeIntervalSince(status.startedAt))),
                    ("Bereik (schatting)", status.rangeText ?? "Onbekend")]
        }
        let last = controller.trips.first.map { "\(Dutch.number($0.distanceKm)) km op \(Dutch.day($0.startedAt))" }
        let range = controller.fuelEstimate.map { "±\(Dutch.number($0.rangeKm)) km" }
        return [("Rit", "Er loopt geen rit"), ("Laatste rit", last ?? "Nog geen"), ("Bereik (schatting)", range ?? "Onbekend")]
    }

    /// Een informatiescherm heeft ruimte voor hooguit drie knoppen.
    private func buttons() -> [CPTextButton] {
        let refuel = button("Getankt") { $0.refuel() }
        guard let active = controller?.active else {
            return [button("Start", style: .confirm) { $0.start() }, refuel]
        }
        let pause = button(active.pausedAt == nil ? "Pauze" : "Rijd verder") { $0.togglePause() }
        return [pause, button("Rond af") { $0.askFinish() }, refuel]
    }

    private func button(_ title: String, style: CPTextButtonStyle = .normal,
                        _ action: @escaping @MainActor (CarPlaySceneDelegate) -> Void) -> CPTextButton {
        CPTextButton(title: title, textStyle: style) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
    }

    private func start() {
        guard let controller else { return }
        controller.logbook.log("carplay start rit")
        if controller.startAutomatically() == .unreadable { tell("Je gegevens zijn nog niet te lezen") }
        refresh()
    }

    private func togglePause() {
        guard let controller, let active = controller.active else { return }
        controller.setBreak(active.pausedAt == nil)
        refresh()
    }

    /// Eerst vragen: een tik per ongeluk zou de rit in tweeën knippen.
    private func askFinish() {
        let yes = CPAlertAction(title: "Rond af", style: .default) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        let no = CPAlertAction(title: "Annuleer", style: .cancel) { [weak self] _ in
            MainActor.assumeIsolated { self?.interface?.dismissTemplate(animated: true, completion: nil) }
        }
        interface?.presentTemplate(CPAlertTemplate(titleVariants: ["Rit afronden?"], actions: [yes, no]), animated: true, completion: nil)
    }

    /// Zonder kilometerstand. De soort kijk je later na, net als bij de opdracht *Rond rit af*.
    private func finish() {
        controller?.logbook.log("carplay rond rit af")
        let saved = controller?.finishAutomatically() != nil
        refresh()
        interface?.dismissTemplate(animated: true) { [weak self] _, _ in
            guard !saved else { return }
            Task { @MainActor in self?.tell("Bewaren is niet gelukt") }
        }
    }

    /// De liters van de bon vul je niet in tijdens het rijden. Het venster staat straks klaar in de app.
    private func refuel() {
        guard let controller else { return }
        controller.showsRefuel = true
        tell("Tankbeurt staat klaar voor later")
    }

    private func tell(_ text: String) {
        let ok = CPAlertAction(title: "Oké", style: .default) { [weak self] _ in
            MainActor.assumeIsolated { self?.interface?.dismissTemplate(animated: true, completion: nil) }
        }
        interface?.presentTemplate(CPAlertTemplate(titleVariants: [text], actions: [ok]), animated: true, completion: nil)
    }
}
