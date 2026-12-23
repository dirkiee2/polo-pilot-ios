import PoloCore
import SwiftUI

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

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(controller)
                .environment(controller.settings)
                .environment(controller.garage)
                .environment(fuel)
                .environment(\.locale, Locale(identifier: "nl_NL"))
                .preferredColorScheme(.dark)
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
        .onOpenURL { _ in tab = .trip }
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
        case "ritten", "kaart", "toevoegen", "splitsen", "sluitcontrole", "nakijken": return .log
        case "statistiek": return .stats
        case "tanken", "getankt": return .fuel
        case "garage", "onderhoud", "kosten", "handschoenenkastje", "voertuig", "terugroepactie", "checklist": return .garage
        case "auto", "auto-rijdt", "auto-leeg", "auto-onder", "parkeren", "instellingen", "startvenster", "plekken", "instelhulp": return .car
        default: return .trip
        }
        #else
        return .car
        #endif
    }
}
