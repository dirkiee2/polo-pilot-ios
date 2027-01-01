import PoloCore
import SwiftUI
import UIKit

@main
struct PoloPilotApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var controller: TripController
    @State private var fuel = FuelService()
    @State private var portal: PortalConnection

    init() {
        let controller = TripController(), portal = PortalConnection()
        _controller = State(initialValue: controller)
        _portal = State(initialValue: portal)
        #if DEBUG
        Demo.apply(to: controller)
        // Een demoscherm haalt niets op.
        if Demo.screen != nil { return }
        #endif
        // Hier en niet bij een scherm: iOS kan de app ook zonder venster starten.
        portal.follow(controller)
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if Demo.screen == "widgets" { WidgetGallery() } else { RootView() }
        #else
        RootView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            content
                .environment(controller)
                .environment(controller.settings)
                .environment(controller.garage)
                .environment(fuel)
                .environment(portal)
                #if DEBUG
                .onAppear { if Demo.screen == "autodata-verbonden" { portal.loadDemo(now: Date()) } }
                #endif
                .environment(\.locale, Locale(identifier: "nl_NL"))
                .modifier(ThemeModifier(settings: controller.settings))
                .tint(.pilot)
        }
        .backgroundTask(.appRefresh(PortalConnection.taskID)) { [portal, controller] in
            await portal.followUp(into: controller)
        }
        .onChange(of: phase) { _, new in
            switch new {
            case .active:
                controller.becameActive()
                #if DEBUG
                if Demo.screen != nil { return }
                #endif
                portal.becameActive()
                Task { await portal.refresh(into: controller, automatic: true) }
            case .background: controller.enteredBackground()
            default: break
            }
        }
    }
}

/// Zet het thema op het hele venster. `preferredColorScheme` gaat in een open blad niet betrouwbaar terug naar Systeem.
private struct ThemeModifier: ViewModifier {
    let settings: Settings

    func body(content: Content) -> some View {
        content.onChange(of: settings.theme, initial: true) { _, theme in
            let style: UIUserInterfaceStyle = switch theme {
            case .dark: .dark
            case .light: .light
            case .system: .unspecified
            }
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                for window in scene.windows { window.overrideUserInterfaceStyle = style }
            }
        }
    }
}

/// `stats` is geen eigen tab: statistiek staat als onderdeel bij de ritten.
enum AppTab: Hashable { case car, log, stats }

/// De vensters van het beginscherm en van buitenaf. Samen in één toestand, zodat er nooit twee tegelijk willen openen.
enum RootSheet: Identifiable {
    case trip, refuel, start, travel, settings, dashboard
    var id: Self { self }
}

struct RootView: View {
    @Environment(TripController.self) private var controller
    @State private var tab = AppTab.initial == .stats ? .log : AppTab.initial
    @State private var logSection: LogSection = AppTab.initial == .stats ? .stats : .trips
    @State private var sheet: RootSheet?
    /// De rit die het tabblad Ritten moet openen.
    @State private var requestedTrip: UUID?
    @State private var didStart = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Auto", systemImage: "car.side.fill", value: AppTab.car) { CarScreen(open: show, openTrip: showTrip) { sheet = $0 } }
            Tab("Ritten", systemImage: "list.bullet.rectangle", value: AppTab.log) { LogScreen(section: $logSection, requestedTrip: $requestedTrip) }
        }
        .onOpenURL { url in
            // Zonder lopende rit opent een widget gewoon de auto.
            if url.host() != "auto", controller.active != nil { controller.showsTrip = true } else { tab = .car }
        }
        .onChange(of: controller.showsTrip, initial: true) {
            guard controller.showsTrip else { return }
            controller.showsTrip = false
            // Een half ingevulde tankbeurt blijft staan. De kaart van de rit staat daarna klaar.
            if controller.active != nil, sheet != .refuel { sheet = .trip }
        }
        .onChange(of: controller.showsRefuel, initial: true) {
            // Is de rit open, dan toont dat venster de tankbeurt zelf.
            guard controller.showsRefuel, sheet != .trip else { return }
            controller.showsRefuel = false
            sheet = .refuel
        }
        .onChange(of: controller.active == nil) {
            if controller.active == nil, sheet == .trip { sheet = nil }
        }
        .onAppear {
            #if DEBUG
            if let screen = Demo.screen {
                switch screen {
                case "rit", "waarschuwing", "pauze", "rijden": sheet = .trip
                case "instellingen", "plekken", "instelhulp": sheet = .settings
                case "startvenster": sheet = .start
                case "dashboard": sheet = .dashboard
                case "opreis", "opreis-kaart", "checklist": sheet = .travel
                default: break
                }
                return
            }
            #endif
            // Wie de app tijdens een rit opent, wil de rit zien.
            if controller.active != nil, sheet == nil { sheet = .trip }
        }
        .sheet(item: $sheet, onDismiss: { showStartedTrip() }) { sheet in
            switch sheet {
            case .trip: TripScreen()
            case .refuel: RefuelSheet()
            case .start: StartSheet { didStart = true }
            case .travel: TravelScreen()
            case .settings: SettingsScreen()
            case .dashboard: DashboardSheet()
            }
        }
        .modifier(ProblemAlert(isActive: sheet == nil))
    }

    private func showTrip(_ id: UUID) {
        requestedTrip = id
        show(.log)
    }

    /// Pas als het startvenster dicht is, kan het venster van de rit open.
    private func showStartedTrip() {
        guard didStart else { return }
        didStart = false
        if controller.active != nil, sheet == nil { sheet = .trip }
    }

    private func show(_ target: AppTab) {
        if target == .stats { logSection = .stats }
        if target == .log { logSection = .trips }
        tab = target == .stats ? .log : target
    }
}

/// Meldt opslag- en leesfouten.
struct ProblemAlert: ViewModifier {
    var isActive = true
    @Environment(TripController.self) private var controller

    func body(content: Content) -> some View {
        content.alert("Let op", isPresented: Binding(get: { isActive && problem != nil }, set: { if !$0 { clearProblem() } })) {
            Button("Oké") {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var problem: String? { controller.problem ?? controller.garage.problem }

    private func clearProblem() {
        controller.problem = nil
        controller.garage.problem = nil
    }
}

extension AppTab {
    static var initial: AppTab {
        #if DEBUG
        switch Demo.screen {
        case "ritten", "ritten-rijdt", "kaart", "toevoegen", "splitsen", "sluitcontrole", "nakijken", "verwijderd", "zoeken", "rapport", "leaseauto",
             "rapport-lease": return .log
        case "statistiek": return .stats
        default: return .car
        }
        #else
        return .car
        #endif
    }
}
