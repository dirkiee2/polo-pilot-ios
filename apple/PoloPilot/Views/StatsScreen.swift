import Charts
import PoloCore
import SwiftUI

/// Onderdeel van het tabblad Ritten, dus zonder eigen NavigationStack.
struct StatsScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var section: LogSection
    @State private var period = StatsPeriod.month
    @State private var offset = 0
    @State private var selected: Date?

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: "nl_NL")
        return calendar
    }

    var body: some View {
        let interval = period.interval(offset: offset, now: Date(), calendar: calendar)
        let stats = Statistics(trips: controller.trips, refuels: controller.refuels, interval: interval, step: period.step, calendar: calendar)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LogHeader(section: $section)
                Picker("Periode", selection: $period) {
                    ForEach(StatsPeriod.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                if let interval { stepper(interval) }
                distance(stats, interval)
                grid {
                    Tile(title: "Ritten", value: "\(stats.tripCount)", caption: "Langste \(Dutch.number(stats.longestKm)) km")
                    Tile(title: "Rijtijd", value: Dutch.duration(stats.drivingSeconds), caption: "Zonder pauzes")
                    Tile(title: "Gemiddeld", value: stats.averageSpeed.map { "\(Dutch.number($0)) km/u" } ?? "–", caption: "Tijdens het rijden")
                    Tile(title: "Zakelijk", value: "\(Dutch.number(stats.businessKm)) km", caption: "Privé \(Dutch.number(stats.personalKm)) km")
                }
                Text("Brandstof").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                grid {
                    Tile(title: "Verbruik", value: stats.consumption.map { Dutch.number($0, decimals: 1) } ?? "–",
                         caption: stats.consumption == nil ? "Na twee volle tanks" : "Liter per 100 km")
                    Tile(title: "Per kilometer", value: stats.costPerKm.map { Dutch.euro($0) } ?? "–", caption: "Alleen brandstof")
                    Tile(title: "Betaald", value: stats.refuelCount == 0 ? "–" : Dutch.euro(stats.paid),
                         caption: stats.paidIsIncomplete ? "Niet elk bedrag bekend" : "Aan de pomp")
                    Tile(title: "Getankt", value: "\(Dutch.number(stats.liters, decimals: 1)) l", caption: "\(stats.refuelCount) keer")
                }
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .background(Color.night)
        .onChange(of: period) {
            offset = 0
            selected = nil
        }
        .onChange(of: offset) { selected = nil }
        .animation(.snappy, value: period)
        .animation(.snappy, value: offset)
    }

    private func grid(@ViewBuilder _ content: () -> some View) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: 16, content: content)
    }

    private func stepper(_ interval: DateInterval) -> some View {
        HStack {
            Button("Vorige periode", systemImage: "chevron.left") { offset -= 1 }
            Spacer()
            Text(title(interval)).font(.headline)
            Spacer()
            Button("Volgende periode", systemImage: "chevron.right") { offset += 1 }.disabled(offset == 0)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private func title(_ interval: DateInterval) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "nl_NL"), calendar: calendar)
        switch period {
        case .week:
            let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
            return "\(Dutch.shortDay(interval.start, now: Date(), calendar: calendar)) t/m \(Dutch.shortDay(last, now: Date(), calendar: calendar))"
        case .month: return interval.start.formatted(style.month(.wide).year())
        case .year, .all: return interval.start.formatted(style.year())
        }
    }

    private func distance(_ stats: Statistics, _ interval: DateInterval?) -> some View {
        let bar = selected.flatMap { calendar.dateInterval(of: period.step, for: $0)?.start }
        let picked = bar.map { start in stats.bars.filter { $0.start == start }.reduce(0) { $0 + $1.km } }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Dutch.number(picked ?? stats.km)) km").font(.largeTitle.bold()).monospacedDigit()
                Text(bar.map(caption) ?? "Gereden").font(.subheadline).foregroundStyle(Color.muted)
            }
            .accessibilityElement(children: .combine)
            if stats.bars.isEmpty {
                Text("Geen ritten in deze periode.").font(.subheadline).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                chart(stats, interval, highlighted: bar)
            }
        }
        .padding(16)
        .background(Color.card, in: .rect(cornerRadius: 20))
    }

    @ViewBuilder
    private func chart(_ stats: Statistics, _ interval: DateInterval?, highlighted: Date?) -> some View {
        let chart = Chart(stats.bars) { bar in
            BarMark(x: .value("Periode", bar.start, unit: period.step, calendar: calendar), y: .value("Kilometers", bar.km))
                .foregroundStyle(by: .value("Soort", bar.purpose.label))
                .cornerRadius(3)
                .opacity(highlighted == nil || highlighted == bar.start ? 1 : 0.4)
        }
        .chartForegroundStyleScale([TripPurpose.personal.label: Color.personalBar, TripPurpose.business.label: Color.businessBar])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartXSelection(value: $selected)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.12))
                AxisValueLabel { if let km = value.as(Double.self) { Text(Dutch.number(km)) } }
            }
        }
        .chartXAxis {
            switch period {
            case .week: AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
            // Midden op de dag, anders zet Charts het label midden in de week.
            case .month: AxisMarks(values: noons(interval)) { _ in AxisValueLabel(format: .dateTime.day(), anchor: .top) }
            case .year: AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow), centered: true) }
            case .all: AxisMarks(values: .stride(by: .year)) { _ in AxisValueLabel(format: .dateTime.year(), centered: true) }
            }
        }
        .frame(height: 200)
        if let interval { chart.chartXScale(domain: interval.start...interval.end) } else { chart }
    }

    private func noons(_ interval: DateInterval?) -> [Date] {
        guard let interval else { return [] }
        return stride(from: 0, to: 29, by: 7).compactMap { calendar.date(byAdding: DateComponents(day: $0, hour: 12), to: interval.start) }.filter { $0 < interval.end }
    }

    private func caption(_ date: Date) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "nl_NL"), calendar: calendar)
        return switch period {
        case .week, .month: date.formatted(style.weekday(.wide).day().month(.wide))
        case .year: date.formatted(style.month(.wide).year())
        case .all: date.formatted(style.year())
        }
    }
}

private extension Color {
    // Samen gecontroleerd op contrast en kleurenblindheid; ook op wit halen beide ruim 3:1.
    static let personalBar = Color(red: 0.224, green: 0.529, blue: 0.898)
    static let businessBar = Color(red: 0.851, green: 0.349, blue: 0.149)
}
