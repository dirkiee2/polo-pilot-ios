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

enum AppTab: Hashable { case trip, log, stats, fuel, settings }

struct RootView: View {
    @Environment(TripController.self) private var controller
    @State private var tab = AppTab.initial

    var body: some View {
        @Bindable var controller = controller
        TabView(selection: $tab) {
            Tab("Rit", systemImage: "road.lanes", value: AppTab.trip) { TripScreen() }
            Tab("Ritten", systemImage: "list.bullet.rectangle", value: AppTab.log) { LogScreen() }
            Tab("Statistiek", systemImage: "chart.bar", value: AppTab.stats) { StatsScreen() }
            Tab("Tanken", systemImage: "fuelpump", value: AppTab.fuel) { FuelScreen() }
            Tab("Instellingen", systemImage: "gearshape", value: AppTab.settings) { SettingsScreen() }
        }
        .onOpenURL { _ in tab = .trip }
        .alert("Let op", isPresented: Binding(get: { controller.problem != nil }, set: { if !$0 { controller.problem = nil } })) {
            Button("Oké") {}
        } message: {
            Text(controller.problem ?? "")
        }
    }
}

extension AppTab {
    static var initial: AppTab {
        #if DEBUG
        switch Demo.screen {
        case "ritten", "kaart": return .log
        case "statistiek": return .stats
        case "tanken", "getankt": return .fuel
        case "instellingen": return .settings
        default: return .trip
        }
        #else
        return .trip
        #endif
    }
}
