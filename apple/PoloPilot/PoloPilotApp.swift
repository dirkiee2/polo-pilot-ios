import PoloCore
import SwiftUI
import UIKit

@main
struct PoloPilotApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var controller: TripController
    @State private var fuel = FuelService()

    init() {
        let controller = TripController()
        _controller = State(initialValue: controller)
        #if DEBUG
        Demo.apply(to: controller)
        #endif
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
                .environment(\.locale, Locale(identifier: "nl_NL"))
                .modifier(ThemeModifier(settings: controller.settings))
                .tint(.pilot)
        }
        .onChange(of: phase) { _, new in
            switch new {
            case .active: controller.becameActive()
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
enum AppTab: Hashable { case car, trip, log, stats, garage, fuel }

struct RootView: View {
    @Environment(TripController.self) private var controller
    @State private var tab = AppTab.initial == .stats ? .log : AppTab.initial
    @State private var logSection: LogSection = AppTab.initial == .stats ? .stats : .trips
    @State private var garagePath = GarageRoute.initial

    var body: some View {
        @Bindable var controller = controller
        TabView(selection: $tab) {
            Tab("Auto", systemImage: "car.side.fill", value: AppTab.car) { CarScreen(open: show, openGarage: show) }
            Tab("Rit", systemImage: "road.lanes", value: AppTab.trip) { TripScreen() }
            Tab("Ritten", systemImage: "list.bullet.rectangle", value: AppTab.log) { LogScreen(section: $logSection) }
            Tab("Garage", systemImage: "wrench.and.screwdriver", value: AppTab.garage) { GarageScreen(path: $garagePath) }
            Tab("Tanken", systemImage: "fuelpump", value: AppTab.fuel) { FuelScreen() }
        }
        .onOpenURL { url in tab = url.host() == "auto" ? .car : .trip }
        .onChange(of: controller.showsTrip, initial: true) {
            guard controller.showsTrip else { return }
            controller.showsTrip = false
            tab = .trip
        }
        .sheet(isPresented: $controller.showsParking) { ParkingSheet() }
        .onAppear {
            #if DEBUG
            if Demo.screen != nil { return }
            #endif
            // Wie de app tijdens een rit opent, wil de rit zien.
            if controller.active != nil { tab = .trip }
        }
        .sheet(isPresented: $controller.showsRefuel) { RefuelSheet() }
        .alert("Let op", isPresented: Binding(get: { problem != nil }, set: { if !$0 { clearProblem() } })) {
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

    private func show(_ target: AppTab) {
        if target == .stats { logSection = .stats }
        if target == .log { logSection = .trips }
        tab = target == .stats ? .log : target
    }

    private func show(_ route: GarageRoute) {
        garagePath = [route]
        tab = .garage
    }
}

extension AppTab {
    static var initial: AppTab {
        #if DEBUG
        switch Demo.screen {
        case "ritten", "kaart", "toevoegen", "splitsen", "sluitcontrole", "nakijken", "zoeken", "reizen", "reis", "rapport", "leaseauto", "rapport-lease": return .log
        case "statistiek": return .stats
        case "tanken", "tanken-kaart", "tanken-grens", "getankt", "bon", "omrijden": return .fuel
        case "garage", "onderhoud", "kosten", "handschoenenkastje", "voertuig", "terugroepactie", "checklist", "autodata": return .garage
        case "auto", "auto-volkswagen", "auto-rijdt", "auto-leeg", "auto-onder", "parkeren", "instellingen", "startvenster", "plekken", "instelhulp": return .car
        default: return .trip
        }
        #else
        return .car
        #endif
    }
}
