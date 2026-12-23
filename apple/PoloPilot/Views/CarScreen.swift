import Charts
import PoloCore
import SwiftUI

/// Beginscherm: de auto, wat er nog in de tank zit en de belangrijkste cijfers.
struct CarScreen: View {
    @Environment(TripController.self) private var controller
    let open: (AppTab) -> Void
    let openGarage: (GarageRoute) -> Void
    @State private var sheet: CarSheet?

    private enum CarSheet: Identifiable {
        case settings, refuel, start, parking
        var id: Self { self }
    }

    var body: some View {
        let now = Date()
        let odometer = CarEstimate.odometer(trips: controller.trips, refuels: controller.refuels, active: controller.active?.trip, car: controller.car, now: now)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    expiry(now)
                    CarView(photo: controller.carPhoto, isDriving: isDriving)
                    FuelGauge(fuel: controller.fuelEstimate, tripRange: controller.active?.rangeKm, hasFactory: controller.car.factory != nil)
                    actions
                    if controller.active == nil, let parking = controller.parking.current {
                        ParkingCard(parking: parking) { sheet = .parking }
                    }
                    if controller.car.plate.isEmpty { setup }
                    MonthsCard(trips: controller.trips) { open(.stats) }
                    HStack(spacing: 16) {
                        ConsumptionCard(periods: FuelLog.consumption(controller.refuels)) { open(.fuel) }
                        CostCard(refuels: controller.refuels, byCard: controller.car.paysFuelByCard) { open(.fuel) }
                    }
                    if let last = controller.trips.first { LastTripCard(trip: last) { open(.log) } }
                    Text("Onderhoud").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    maintenance(odometer, now)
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
                ToolbarItem(placement: .topBarTrailing) { Button("Instellingen", systemImage: "gearshape") { sheet = .settings } }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .settings: SettingsScreen()
                case .refuel: RefuelSheet()
                case .start: StartSheet()
                case .parking: ParkingSheet()
                }
            }
        }
        #if DEBUG
        .onAppear {
            if ["instellingen", "plekken", "instelhulp"].contains(Demo.screen ?? "") { sheet = .settings }
            if Demo.screen == "startvenster" { sheet = .start }
            if Demo.screen == "parkeren" { sheet = .parking }
        }
        #endif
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
        if let active = controller.active {
            return (active.pausedAt == nil ? "Onderweg" : "Pauze") + " · \(Dutch.number(active.trip.gpsMeters / 1000)) km"
        }
        return PlaceRules.label(controller.trips.first?.end, in: controller.places).map { "Bij \($0)" } ?? "Geparkeerd"
    }

    private var actions: some View {
        HStack(alignment: .top) {
            QuickAction(title: controller.active == nil ? "Start rit" : "Naar rit", symbol: "road.lanes", isPrimary: true) {
                if controller.active == nil { sheet = .start } else { open(.trip) }
            }
            QuickAction(title: "Getankt", symbol: "fuelpump.fill") { sheet = .refuel }
            QuickAction(title: "Prijzen", symbol: "eurosign") { open(.fuel) }
            QuickAction(title: "Naar auto", symbol: "figure.walk") { controller.trips.first?.end?.walk() }
                .disabled(controller.active != nil || controller.trips.first?.end?.coordinate == nil)
        }
    }

    private var setup: some View {
        Button { sheet = .settings } label: {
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

    @ViewBuilder
    private func maintenance(_ odometer: Int?, _ now: Date) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 16) {
            Tile(title: "Kilometerstand", value: odometer.map { Dutch.number(Double($0)) } ?? "–", caption: odometer == nil ? "Nog niet ingevuld" : "Schatting in km")
            inspectionTile(now)
            serviceTile(odometer, now)
            if let use = controller.personalUse { personalTile(use) }
            if controller.car.hasRecall {
                garageLink(.recalls) { Tile(title: "Terugroepactie", value: "Open", caption: "Volgens de RDW", status: .late) }
            }
        }
    }

    private func inspectionTile(_ now: Date) -> some View {
        garageLink(.maintenance) {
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
        return garageLink(.maintenance) { Tile(title: "Volgende beurt", value: value, caption: caption, status: status) }
    }

    private func personalTile(_ use: PersonalUse) -> some View {
        Button { open(.log) } label: {
            Tile(title: "Privé dit jaar", value: "\(Dutch.number(use.wholeKm)) km", caption: "Van \(Dutch.number(use.limitKm)) km",
                 status: use.status, statusText: use.statusText)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opent je ritten")
    }

    private func garageLink(_ route: GarageRoute, @ViewBuilder _ tile: () -> some View) -> some View {
        Button { openGarage(route) } label: { tile() }
            .buttonStyle(.plain)
            .accessibilityHint("Opent de garage")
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

private struct ConsumptionCard: View {
    let periods: [Consumption]
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.0

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "Verbruik")
                if let average = FuelLog.average(periods) {
                    CountingNumber(value: average, decimals: 1).font(.title.bold())
                    Text("Liter per 100 km").font(.caption).foregroundStyle(Color.muted)
                } else {
                    Text("–").font(.title.bold())
                    Text("Na twee volle tanks").font(.caption).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
                if periods.count >= 2 {
                    Sparkline(values: periods.suffix(8).map(\.per100))
                        .trim(from: 0, to: reduceMotion ? 1 : progress)
                        .stroke(Color.pilot, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .frame(height: 34).padding(.vertical, 2).accessibilityHidden(true)
                }
            }
            .frame(height: 132)
            .card()
        }
        .buttonStyle(.plain)
        .onAppear { withAnimation(.easeOut(duration: 1.1).delay(0.3)) { progress = 1 } }
    }
}

private struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        guard values.count > 1, let low = values.min(), let high = values.max() else { return Path() }
        let span = high - low
        return Path { path in
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: rect.minX + rect.width * Double(index) / Double(values.count - 1),
                                    y: span == 0 ? rect.midY : rect.maxY - rect.height * (value - low) / span)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }
}

private struct CostCard: View {
    let refuels: [Refuel]
    /// Met een tankpas is een prijs per kilometer niet jouw kostenpost.
    let byCard: Bool
    let action: () -> Void

    var body: some View {
        let interval = StatsPeriod.month.interval(now: Date(), calendar: .current)
        let stats = Statistics(trips: [], refuels: refuels, interval: interval, step: .day, calendar: .current)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(title: "Brandstof")
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("€").font(.title2.bold())
                    CountingNumber(value: stats.paid).font(.title.bold())
                }
                Text(stats.refuelCount == 1 ? "1 keer getankt deze maand" : "\(stats.refuelCount) keer getankt deze maand")
                    .font(.caption).foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                if byCard {
                    Text("Via de tankpas").font(.subheadline.weight(.semibold))
                } else if let perKm = FuelLog.costPerKm(FuelLog.consumption(refuels)) {
                    Text("\(Dutch.euro(perKm, decimals: 3)) per km").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            .frame(height: 132)
            .card()
        }
        .buttonStyle(.plain)
    }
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
