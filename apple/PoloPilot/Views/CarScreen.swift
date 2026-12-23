import Charts
import PoloCore
import SwiftUI

/// Waar je vanaf het tabblad Auto heen kunt.
enum CarRoute: Hashable {
    case carData, vehicle, maintenance, refuels, recalls, myCar

    static var initial: [CarRoute] {
        #if DEBUG
        switch Demo.screen {
        case "autodata": return [.carData]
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
    let open: (AppTab) -> Void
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
                    ActiveTripCard()
                    CarView(photo: controller.carPhoto, isDriving: isDriving)
                    FuelGauge(fuel: controller.fuelEstimate, tripRange: controller.active?.rangeKm, hasFactory: controller.car.factory != nil)
                    actions
                    if controller.car.plate.isEmpty { setup }
                    figures(odometer, now)
                    MonthsCard(trips: controller.trips) { open(.stats) }
                    if let last = controller.trips.first { LastTripCard(trip: last) { open(.log) } }
                    more
                }
                .padding()
            }
            #if DEBUG
            .defaultScrollAnchor(Demo.screen == "auto-onder" ? .bottom : .top)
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
                }
            }
        }
    }

    @ViewBuilder
    private func expiry(_ now: Date) -> some View {
        let built = Bundle.main.object(forInfoDictionaryKey: "BuildDate") as? String ?? ""
        if let days = TestBuild.daysLeft(buildDate: built, now: now), days < 14 {
            let left = days == 0 ? "verloopt vandaag" : "werkt nog \(days) \(days == 1 ? "dag" : "dagen")"
            Label("Deze testversie \(left). Werk bij via TestFlight.", systemImage: "clock.badge.exclamationmark")
                .font(.subheadline).foregroundStyle(Color.warning)
        }
    }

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
        HStack(alignment: .top) {
            QuickAction(title: controller.active == nil ? "Start rit" : "Naar rit", symbol: "road.lanes", isPrimary: true) {
                if controller.active == nil { present(.start) } else { controller.showsTrip = true }
            }
            QuickAction(title: "Getankt", symbol: "fuelpump.fill") { controller.showsRefuel = true }
            QuickAction(title: "Autodata", symbol: "square.and.arrow.down") { path = [.carData] }
            QuickAction(title: "Op reis", symbol: "suitcase.fill") { present(.travel) }
        }
    }

    private var setup: some View {
        NavigationLink(value: CarRoute.myCar) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stel je auto in").font(.headline)
                    Text("Vul je kenteken in voor de APK-datum, of kies een eigen foto.").font(.subheadline).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading)
            } icon: {
                Image(systemName: "car.side.fill").font(.title2)
            }
            .card()
        }
    }

    private func figures(_ odometer: Int?, _ now: Date) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 16) {
            Tile(title: "Kilometerstand", value: odometer.map { Dutch.number(Double($0)) } ?? "–", caption: odometer == nil ? "Nog niet ingevuld" : "Schatting in km")
            inspectionTile(now)
            serviceTile(odometer, now)
            consumptionTile
            if let use = controller.personalUse { personalTile(use) }
            if controller.car.hasRecall {
                carLink(.recalls) { Tile(title: "Terugroepactie", value: "Open", caption: "Volgens de RDW", status: .late) }
            }
        }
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
        let car = controller.car
        let status = GarageReminders.serviceStatus(ServicePlan(car: car), odometer: odometer, now: now, calendar: .current)
        let left = car.serviceKm.flatMap { service in odometer.map { service - $0 } }
        let value: String = left.map { $0 < 0 ? "Nu nodig" : "\(Dutch.number(Double($0))) km" } ?? car.serviceDate.map { Dutch.day($0) } ?? "–"
        let caption: String = car.serviceKm.map { "Bij \(Dutch.number(Double($0))) km" } ?? (car.serviceDate == nil ? "Nog niet ingevuld" : "Uiterlijk op")
        return carLink(.maintenance) { Tile(title: "Volgende beurt", value: value, caption: caption, status: status) }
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
            Tile(title: "Privé dit jaar", value: "\(Dutch.number(use.wholeKm)) km", caption: "Van \(Dutch.number(use.limitKm)) km",
                 status: use.status, statusText: use.statusText)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opent je ritten")
    }

    private func carLink(_ route: CarRoute, @ViewBuilder _ tile: () -> some View) -> some View {
        NavigationLink(value: route) { tile() }
            .buttonStyle(.plain)
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Meer over je auto").font(.title2.bold()).accessibilityAddTraits(.isHeader).padding(.bottom, 8)
            row(.carData, "Alle gegevens van Volkswagen", "square.and.arrow.down")
            row(.vehicle, "Voertuigkaart", "car.side.fill")
            row(.maintenance, "Onderhoud", "wrench.and.screwdriver.fill")
            row(.refuels, "Tankbeurten", "fuelpump.fill")
            row(.recalls, "Terugroepacties", "exclamationmark.arrow.circlepath")
            row(.myCar, "Mijn auto", "gearshape.fill")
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

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title3.weight(.semibold))
                    .foregroundStyle(isPrimary ? Color.night : Color.primary)
                    .frame(width: 58, height: 58)
                    .background(isPrimary ? Color.pilot : Color.primary.opacity(0.12), in: .circle)
                Text(title).font(.footnote.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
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
    /// Tijdens een rit gaat de zelf ingevulde actieradius voor.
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
                    if let fuel { Text("\(Dutch.number(fuel.liters)) l").font(.title3.weight(.medium)).monospacedDigit() }
                }
            } else {
                Text("Bereik nog onbekend").font(.title3.bold())
                Text(hasFactory ? "Noteer een volle tank met kilometerstand. Dan schat de app je bereik."
                     : "Noteer twee keer een volle tank met kilometerstand. Dan schat de app je bereik uit je eigen verbruik.")
                    .font(.subheadline).foregroundStyle(Color.muted)
            }
            if tripRange == nil, let source = fuel?.sourceText() {
                Text(source).font(.subheadline).foregroundStyle(Color.muted)
            }
            if fuel?.isFactory == true {
                Text("Schatting volgens fabrieksopgave").font(.subheadline).foregroundStyle(Color.muted)
            }
            if let fuel {
                GeometryReader { frame in
                    Capsule().fill(Color.primary.opacity(0.14))
                    Capsule().fill(LinearGradient(colors: fuel.level < 0.15 ? [.warning, .warning] : [Color.pilot, Color(red: 0.35, green: 0.90, blue: 0.80)],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(10, frame.size.width * level))
                }
                .frame(height: 10)
                .onAppear { update(fuel.level) }
                .onChange(of: fuel.level) { _, new in update(new) }
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func update(_ new: Double) {
        if reduceMotion { level = new } else { withAnimation(.spring(duration: 1.2, bounce: 0.2)) { level = new } }
    }
}

private struct CardTitle: View {
    let title: String

    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Color.muted)
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.primary.opacity(0.5)).accessibilityHidden(true)
        }
    }
}

private struct MonthsCard: View {
    let trips: [Trip]
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasGrown = false

    var body: some View {
        let months = Statistics.recentMonths(trips, count: 6, now: Date(), calendar: .current)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "Deze maand gereden")
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    CountingNumber(value: months.last?.km ?? 0).font(.largeTitle.bold())
                    Text("km").font(.title3.weight(.medium)).foregroundStyle(Color.muted)
                }
                Chart(months, id: \.start) { month in
                    BarMark(x: .value("Maand", Self.name(month.start)), y: .value("Kilometers", hasGrown || reduceMotion ? month.km : 0), width: .ratio(0.55))
                        .foregroundStyle(month.start == months.last?.start ? Color.pilot : Color.primary.opacity(0.28))
                        .cornerRadius(4)
                }
                .chartYScale(domain: 0...max(1, months.map(\.km).max() ?? 1))
                .chartYAxis(.hidden)
                .chartXAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(Color.muted) } }
                .frame(height: 110)
                .accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.2)) { hasGrown = true } }
    }

    private static func name(_ date: Date) -> String { date.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).month(.abbreviated)) }
}

private struct LastTripCard: View {
    @Environment(TripController.self) private var controller
    let trip: Trip
    let action: () -> Void
    @State private var route: Route?

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                if let route, !route.isEmpty {
                    RouteMap(trip: trip, route: route, refuels: [], isInteractive: false)
                        .frame(height: 150).allowsHitTesting(false).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: "Laatste rit · \(Dutch.day(trip.startedAt))")
                    Text("\(Dutch.number(trip.distanceKm)) km").font(.title.bold()).monospacedDigit()
                    Text("\(Dutch.duration(trip.drivingSeconds(at: trip.endedAt ?? trip.startedAt))) rijden · \(trip.purpose.label)")
                        .font(.subheadline).foregroundStyle(Color.muted)
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card)
            .clipShape(.rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .task(id: trip.id) { route = await controller.route(of: trip.id) }
    }
}
