import CoreLocation
import PoloCore
import SwiftUI
import UIKit

/// Waar je vanaf het tabblad Auto heen kunt.
enum CarRoute: Hashable {
    case carData, vehicle, maintenance, refuels, recalls, myCar, automation, backup

    static var initial: [CarRoute] {
        #if DEBUG
        switch Demo.screen {
        case "autodata", "autodata-verbonden", "autodata-inloggen": return [.carData]
        case "voertuig": return [.vehicle]
        case "onderhoud": return [.maintenance]
        case "tankbeurten": return [.refuels]
        case "terugroepactie": return [.recalls]
        default: return []
        }
        #else
        return []
        #endif
    }
}

/// Beginscherm: de auto, wat er nog in de tank zit en alle gegevens erover.
struct CarScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(Settings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    let open: (AppTab) -> Void
    /// Opent een rit in het tabblad Ritten.
    let openTrip: (UUID) -> Void
    let present: (RootSheet) -> Void
    @State private var path = CarRoute.initial

    var body: some View {
        let now = Date()
        let odometer = CarEstimate.odometer(trips: controller.trips, refuels: controller.refuels, active: controller.active?.trip, car: controller.car, now: now)
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    expiry(now)
                    warning(now)
                    setup
                    ActiveTripCard()
                    CarView(photo: controller.carPhoto, isDriving: isDriving, maxHeight: 150)
                    FuelGauge(fuel: controller.fuelEstimate, tripRange: controller.active?.rangeKm, hasFactory: controller.car.factory != nil)
                    actions
                    if let last = controller.trips.first { LastTripRow(trip: last) { openTrip(last.id) } }
                    figures(odometer, now)
                    if !controller.portalFields.isEmpty { volkswagen }
                    more
                }
                .padding()
            }
            #if DEBUG
            .defaultScrollAnchor(Self.demoAnchor)
            #endif
            .background {
                LinearGradient(colors: [.nightTop, .night], startPoint: .top, endPoint: .center).ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Instellingen", systemImage: "gearshape") { present(.settings) } }
            }
            .navigationDestination(for: CarRoute.self) { route in
                switch route {
                case .carData: CarDataScreen()
                case .vehicle: VehicleCardScreen()
                case .maintenance: MaintenanceScreen()
                case .refuels: RefuelLog()
                case .recalls: RecallScreen()
                case .myCar: CarSettings(car: controller.car)
                case .automation: AutomationGuide()
                case .backup: BackupScreen()
                }
            }
        }
    }

    #if DEBUG
    private static var demoAnchor: UnitPoint {
        switch Demo.screen {
        case "auto-onder", "auto-volkswagen": .bottom
        case "auto-midden": .center
        default: .top
        }
    }
    #endif

    @ViewBuilder
    private func expiry(_ now: Date) -> some View {
        let built = Bundle.main.object(forInfoDictionaryKey: "BuildDate") as? String ?? ""
        if let days = TestBuild.daysLeft(buildDate: built, now: now), days < 14 {
            let left = days == 0 ? "verloopt vandaag" : "werkt nog \(days) \(days == 1 ? "dag" : "dagen")"
            Label("Deze testversie \(left). Werk bij via TestFlight.", systemImage: "clock.badge.exclamationmark")
                .font(.subheadline).foregroundStyle(Color.warning)
        }
    }

    // MARK: - Waarschuwing en instellen

    @ViewBuilder
    private func warning(_ now: Date) -> some View {
        let refused = controller.authorization == .denied || controller.authorization == .restricted
        if let found = HomeWarning.current(locationRefused: refused, hasLocationAccess: controller.hasLocationAccess, isPrecise: controller.isPrecise,
                                             lastStartShortcut: settings.lastStartShortcut, now: now, calendar: .current) {
            Button {
                if case .shortcutQuiet = found {
                    path = [.automation]
                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label(found.text(now: now, calendar: .current), systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.warning)
                    .multilineTextAlignment(.leading)
                    .card()
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var setup: some View {
        let items = settings.hidesSetup ? [] : SetupItem.open(
            lastStartShortcut: settings.lastStartShortcut, plate: controller.car.plate,
            hasVehicleDetails: controller.vehicle.details(for: controller.car.plate) != nil, backupIsOn: controller.autoBackup.isOn)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Nog instellen").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Verberg") { settings.hidesSetup = true }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Verberg de kaart Nog instellen")
                }
                ForEach(items, id: \.self) { item in
                    switch item {
                    case .automaticTrips: row(.automation, "Ritten vanzelf laten vastleggen", "wand.and.sparkles")
                    case .vehicle:
                        row(.myCar, LicensePlate.isValid(controller.car.plate) ? "RDW-gegevens ophalen" : "Kenteken en RDW-gegevens", "car.side.fill")
                    case .backup: row(.backup, "Automatische back-up aanzetten", "externaldrive")
                    }
                }
            }
            .card()
        }
    }

    // MARK: - Auto en knoppen

    private var isDriving: Bool { controller.active.map { $0.pausedAt == nil } ?? false }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(controller.car.name).font(.largeTitle.bold())
            HStack(spacing: 10) {
                if !controller.car.plate.isEmpty { PlateView(plate: controller.car.plate) }
                Label(statusText, systemImage: isDriving ? "road.lanes" : "parkingsign.circle.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.muted).lineLimit(1)
            }
        }
    }

    private var statusText: String {
        if let active = controller.active { return active.pausedAt == nil ? "Onderweg" : "Pauze" }
        return PlaceRules.label(controller.trips.first?.end, in: controller.places).map { "Bij \($0)" } ?? "Geparkeerd"
    }

    private var actions: some View {
        // Bij heel grote letters staan de knoppen onder elkaar.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top))
        return layout {
            QuickAction(title: controller.active == nil ? "Start rit" : "Naar rit", symbol: "road.lanes", isPrimary: true) {
                if controller.active == nil { present(.start) } else { controller.showsTrip = true }
            }
            QuickAction(title: "Getankt", symbol: "fuelpump.fill") { controller.showsRefuel = true }
            QuickAction(title: "Op reis", symbol: "suitcase.fill") { present(.travel) }
        }
    }

    // MARK: - Tegels

    private func figures(_ odometer: Int?, _ now: Date) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: 16) {
            odometerTile(odometer, now)
            serviceTile(odometer, now)
            inspectionTile(now)
            consumptionTile
            if let use = controller.personalUse { personalTile(use) }
            if controller.car.hasRecall {
                carLink(.recalls) { Tile(title: "Terugroepactie", value: "Open", caption: "Volgens de RDW", status: .late) }
            }
        }
    }

    private func odometerTile(_ odometer: Int?, _ now: Date) -> some View {
        let note = OdometerNote.text(trips: controller.trips, refuels: controller.refuels, car: controller.car,
                                     active: controller.active?.trip, now: now, calendar: .current)
        return Button { present(.dashboard) } label: {
            Tile(title: "Kilometerstand", value: odometer.map { Dutch.number(Double($0)) } ?? "–", caption: note, captionLines: 2)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Vul de stand van je dashboard in")
    }

    private func inspectionTile(_ now: Date) -> some View {
        carLink(.maintenance) {
            if let due = controller.car.inspectionDue {
                let days = GarageReminders.days(until: due, now: now, calendar: .current)
                Tile(title: "APK", value: days < 0 ? "Verlopen" : days < 90 ? "\(days) dagen" : Dutch.day(due), caption: days < 90 ? "Tot \(Dutch.day(due))" : "Geldig tot",
                     status: GarageReminders.inspectionStatus(due, now: now, calendar: .current))
            } else {
                Tile(title: "APK", value: "–", caption: "Via kenteken")
            }
        }
    }

    private func serviceTile(_ odometer: Int?, _ now: Date) -> some View {
        let next = ServiceSummary(ServicePlan(car: controller.car), odometer: odometer, now: now, calendar: .current)
        return carLink(.maintenance) {
            Tile(title: "Volgende beurt", value: next.value, caption: next.caption, status: next.status, captionLines: 2)
        }
    }

    private var consumptionTile: some View {
        let average = FuelLog.average(FuelLog.consumption(controller.refuels))
        return carLink(.refuels) {
            Tile(title: "Gemiddeld verbruik", value: average.map { Dutch.number($0, decimals: 1) } ?? "–",
                 caption: average == nil ? "Na twee volle tanks" : "Liter per 100 km")
        }
    }

    private func personalTile(_ use: PersonalUse) -> some View {
        Button { open(.log) } label: {
            Tile(title: "Privé", value: use.leftText, caption: use.text, status: use.status, statusText: use.statusText)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opent je ritten")
    }

    private func carLink(_ route: CarRoute, @ViewBuilder _ tile: () -> some View) -> some View {
        NavigationLink(value: route) { tile() }
            .buttonStyle(.plain)
    }

    // MARK: - Volkswagen en meer

    private var volkswagen: some View {
        let highlights = PortalHighlights(controller.portalFields)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Van Volkswagen").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ForEach(Array(highlights.warnings.enumerated()), id: \.offset) { _, item in
                Label("Waarschuwing: \(item.title)", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.warning)
            }
            ForEach(Array(highlights.values.enumerated()), id: \.offset) { _, item in
                LabeledContent(item.title, value: item.value).font(.subheadline)
            }
            Text(highlights.measured).font(.caption).foregroundStyle(Color.muted)
            row(.carData, "Alle gegevens", "list.bullet")
        }
        .card()
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Meer over je auto").font(.title2.bold()).accessibilityAddTraits(.isHeader).padding(.bottom, 8)
            row(.maintenance, "Onderhoud", "wrench.and.screwdriver.fill")
            row(.refuels, "Tankbeurten", "fuelpump.fill")
            row(.vehicle, "Voertuig en terugroepacties", "car.side.fill")
            row(.carData, "Gegevens van Volkswagen", "square.and.arrow.down")
        }
    }

    private func row(_ route: CarRoute, _ title: String, _ symbol: String) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(Color.pilot).frame(width: 28).accessibilityHidden(true)
                Text(title).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.primary.opacity(0.5)).accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Lijsten en formulieren op dezelfde achtergrond als de schermen met kaarten.
    func nightBackground() -> some View {
        scrollContentBackground(.hidden).background(Color.night)
    }

    func card() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Color.card, in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
    }
}

private struct QuickAction: View {
    let title: String
    let symbol: String
    var isPrimary = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 8))
        Button(action: action) {
            layout {
                Image(systemName: symbol).font(.title3.weight(.semibold))
                    .foregroundStyle(isPrimary ? Color.night : Color.primary)
                    .frame(width: 58, height: 58)
                    .background(isPrimary ? Color.pilot : Color.primary.opacity(0.12), in: .circle)
                Text(title).font(.footnote.weight(.medium)).foregroundStyle(Color.primary).lineLimit(isLarge ? nil : 1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .center)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Telt bij het verschijnen op naar de waarde.
private struct CountingNumber: View {
    let value: Double
    var decimals = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    var body: some View {
        Text(Dutch.number(shown, decimals: decimals))
            .monospacedDigit()
            .contentTransition(.numericText(value: shown))
            .onAppear { update() }
            .onChange(of: value) { update() }
            .accessibilityLabel(Dutch.number(value, decimals: decimals))
    }

    private func update() {
        if reduceMotion { shown = value } else { withAnimation(.snappy(duration: 0.9)) { shown = value } }
    }
}

private struct FuelGauge: View {
    let fuel: CarEstimate.Fuel?
    /// Tijdens een rit gaat het zelf ingevulde bereik voor.
    let tripRange: Double?
    let hasFactory: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var level = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let range = tripRange ?? fuel?.rangeKm {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("±").font(.title2.bold())
                    CountingNumber(value: max(0, range)).font(.system(size: 44, weight: .bold, design: .rounded))
                    Text("km bereik").font(.title3.weight(.medium)).foregroundStyle(Color.muted)
                    Spacer()
                    if let liters = fuel?.liters { Text("\(Dutch.number(liters)) l").font(.title3.weight(.medium)).monospacedDigit() }
                }
            } else {
                Text("Bereik nog onbekend").font(.title3.bold())
                Text(hasFactory ? "Noteer een volle tank, of tik op Kilometerstand en vul je actieradius in."
                     : "Tik op Kilometerstand en vul je actieradius in. Na twee volle tanks met kilometerstand schat de app hem zelf.")
                    .font(.subheadline).foregroundStyle(Color.muted)
            }
            if let source = fuel?.sourceText() {
                Text(source).font(.subheadline).foregroundStyle(Color.muted)
            } else if tripRange != nil {
                Text("Ingevuld van het dashboard, min gereden. Schatting.").font(.subheadline).foregroundStyle(Color.muted)
            }
            if fuel?.isFactory == true {
                Text("Schatting volgens fabrieksopgave").font(.subheadline).foregroundStyle(Color.muted)
            }
            if let current = fuel?.level {
                GeometryReader { frame in
                    Capsule().fill(Color.primary.opacity(0.14))
                    Capsule().fill(LinearGradient(colors: current < 0.15 ? [.warning, .warning] : [Color.pilot, Color(red: 0.35, green: 0.90, blue: 0.80)],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(10, frame.size.width * level))
                }
                .frame(height: 10)
                .onAppear { update(current) }
                .onChange(of: current) { _, new in update(new) }
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func update(_ new: Double) {
        if reduceMotion { level = new } else { withAnimation(.spring(duration: 1.2, bounce: 0.2)) { level = new } }
    }
}

/// De laatste rit in het kort. Een tik opent hem bij Ritten.
private struct LastTripRow: View {
    @Environment(TripController.self) private var controller
    let trip: Trip
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Laatste rit").font(.subheadline.weight(.medium)).foregroundStyle(Color.muted)
                    Text("\(Dutch.relativeDay(trip.startedAt, now: Date(), calendar: .current)) · \(Dutch.times(trip.startedAt, trip.endedAt))")
                        .font(.headline).monospacedDigit()
                    Text("\(name(trip.start) ?? "Onbekend vertrek") → \(name(trip.end) ?? "onbekende aankomst")")
                        .font(.subheadline).foregroundStyle(Color.muted).lineLimit(2)
                }
                Spacer(minLength: 0)
                Text("\(Dutch.number(trip.distanceKm)) km").font(.title3.bold()).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.primary.opacity(0.5)).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opent deze rit")
    }

    private func name(_ place: Place?) -> String? { PlaceRules.label(place, in: controller.places) }
}
