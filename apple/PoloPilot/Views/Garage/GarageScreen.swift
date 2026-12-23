import PoloCore
import SwiftUI

/// Waar je in het tabblad Garage heen kunt.
enum GarageRoute: Hashable {
    case vehicle, recalls, maintenance, costs, glovebox, checklist, carData

    static var initial: [GarageRoute] {
        #if DEBUG
        switch Demo.screen {
        case "voertuig": return [.vehicle]
        case "terugroepactie": return [.recalls]
        case "checklist": return [.checklist]
        case "onderhoud": return [.maintenance]
        case "kosten": return [.costs]
        case "handschoenenkastje": return [.glovebox]
        case "autodata": return [.carData]
        default: return []
        }
        #else
        return []
        #endif
    }
}

struct GarageScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(Settings.self) private var settings
    @Binding var path: [GarageRoute]
    @State private var isDenied = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    link(.vehicle, "Voertuigkaart", "Gegevens van de RDW", "car.side.fill")
                    link(.recalls, "Terugroepacties", controller.car.hasRecall ? "Er staat er een open" : "Volgens de RDW", "exclamationmark.arrow.circlepath")
                    link(.maintenance, "Onderhoud", "Beurten, APK, banden en facturen", "wrench.and.screwdriver.fill")
                    link(.costs, "Kosten", "Per maand en per kilometer", "eurosign.circle.fill")
                    link(.glovebox, "Handschoenenkastje", "Bandenspanning, pechhulp en papieren", "cross.case.fill")
                    link(.checklist, "Reischecklist", "Wat je per land nodig hebt", "checklist")
                    link(.carData, "Autodata (proef)", "Uit het portaal van Volkswagen", "square.and.arrow.down")
                    NavigationLink { CarSettings(car: controller.car) } label: {
                        GarageRow(title: "Mijn auto", subtitle: "Kenteken, foto en tankinhoud", symbol: "gearshape.fill")
                    }
                    .buttonStyle(.plain)
                    reminders
                }
                .padding()
            }
            .background(Color.night)
            .navigationTitle("Garage")
            .navigationDestination(for: GarageRoute.self) { route in
                switch route {
                case .vehicle: VehicleCardScreen()
                case .recalls: RecallScreen()
                case .maintenance: MaintenanceScreen()
                case .costs: CostsScreen()
                case .glovebox: GloveboxScreen()
                case .checklist: ChecklistScreen()
                case .carData: CarDataScreen()
                }
            }
        }
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Herinner mij aan APK en onderhoud", isOn: Binding(get: { settings.garageReminders }, set: { on in
                Task { isDenied = !(await controller.setGarageReminders(on)) }
            }))
            Text(isDenied ? "Meldingen staan uit. Zet ze aan in Instellingen op je iPhone, bij Polo Pilot." : "Een melding om 10:00, ruim op tijd.")
                .font(.caption).foregroundStyle(isDenied ? Color.warning : Color.muted)
        }
        .card()
    }

    private func link(_ route: GarageRoute, _ title: String, _ subtitle: String, _ symbol: String) -> some View {
        NavigationLink(value: route) { GarageRow(title: title, subtitle: subtitle, symbol: symbol) }
            .buttonStyle(.plain)
    }
}

private struct GarageRow: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.pilot).frame(width: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.primary.opacity(0.5)).accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary)
        .card()
        .accessibilityElement(children: .combine)
    }
}
