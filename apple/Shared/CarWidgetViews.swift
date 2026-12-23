import PoloCore
import SwiftUI
import WidgetKit

// De weergaven van de auto-widget. Ze staan hier, zodat de app ze ook als voorbeeld kan tonen.
// Geen kenteken en geen adressen: dit is ook op een vergrendelde iPhone te zien.

/// De rit van nu, of de laatste.
private struct RideSummary {
    let title: String
    let symbol: String
    let value: String
    let detail: String
    var tint = Color.pilot

    init(_ snapshot: WidgetSnapshot, isStale: Bool) {
        if let status = snapshot.status {
            title = status.headline()
            symbol = status.symbol
            value = status.kmText
            detail = isStale ? "Stand van \(Dutch.clock(status.updatedAt))" : status.rangeText.map { "Bereik \($0)" } ?? "Onderweg"
            tint = status.accent
        } else if let last = snapshot.last {
            title = "Laatste rit"
            symbol = "road.lanes"
            value = "\(Dutch.number(last.km)) km"
            detail = Dutch.day(last.endedAt)
        } else {
            title = "Nog geen rit"
            symbol = "road.lanes"
            value = "–"
            detail = "Start in de app"
        }
    }
}

/// De cijfers van de auto, als tekst. Wat ontbreekt, is een streepje.
private struct CarFigures {
    let odometer: String
    let range: String
    let rangeTitle: String
    let month: String
    let dueTitle: String
    let due: String
    let dueStatus: DueStatus?

    init(_ snapshot: WidgetSnapshot, now: Date) {
        let car = snapshot.car ?? WidgetCar()
        odometer = car.odometer.map { "\(Dutch.number(Double($0))) km" } ?? "–"
        // Tijdens een rit is het bereik van de rit nieuwer.
        range = (snapshot.status?.rangeKm ?? car.rangeKm).map { "±\(Dutch.number(Double($0))) km" } ?? "–"
        rangeTitle = car.isFactory == true ? "Bereik, fabriek" : "Bereik, schatting"
        month = car.kmThisMonth(at: now, calendar: .current).map { "\(Dutch.number($0)) km" } ?? "–"
        let next = car.nextDue(at: now, calendar: .current)
        dueTitle = next?.title ?? "APK of beurt"
        due = next?.text() ?? "–"
        dueStatus = next?.status
    }

    var dueColor: Color {
        switch dueStatus {
        case .late?: .late
        case .soon?: .warning
        default: .primary
        }
    }
}

private struct Figure: View {
    let title: String
    let value: String
    var color = Color.primary

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(Color.muted)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct CarMediumView: View {
    let snapshot: WidgetSnapshot
    let now: Date
    var isStale = false

    var body: some View {
        let ride = RideSummary(snapshot, isStale: isStale), car = CarFigures(snapshot, now: now)
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: ride.symbol).font(.title3.weight(.semibold)).foregroundStyle(ride.tint)
                    .widgetAccentable().accessibilityHidden(true)
                Text(ride.title).font(.caption.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 0)
                Text(ride.value).font(.title2.bold()).monospacedDigit().widgetAccentable()
                Text(ride.detail).font(.caption).foregroundStyle(Color.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: 112, alignment: .leading)
            .accessibilityElement(children: .combine)
            VStack(spacing: 6) {
                Figure(title: "Kilometerstand", value: car.odometer)
                Figure(title: car.rangeTitle, value: car.range)
                Figure(title: "Deze maand", value: car.month)
                Figure(title: car.dueTitle, value: car.due, color: car.dueColor)
            }
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct CarLargeView: View {
    let snapshot: WidgetSnapshot
    let now: Date
    var isStale = false

    var body: some View {
        let ride = RideSummary(snapshot, isStale: isStale), car = CarFigures(snapshot, now: now)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Label(ride.title, systemImage: ride.symbol).font(.headline).foregroundStyle(ride.tint).widgetAccentable()
                Text(ride.value).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit().widgetAccentable()
                Text(ride.detail).font(.subheadline).foregroundStyle(Color.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Figure(title: car.rangeTitle, value: car.range)
                if let level = snapshot.car?.tankLevel {
                    ProgressView(value: min(1, max(0, level)))
                        .tint(level < 0.15 ? Color.warning : Color.pilot)
                        .widgetAccentable()
                        .accessibilityLabel("Tank, schatting")
                }
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Figure(title: "Kilometerstand", value: car.odometer)
                    Figure(title: "Deze maand", value: car.month)
                }
                GridRow {
                    Figure(title: car.dueTitle, value: car.due, color: car.dueColor)
                    if let status = snapshot.status {
                        Figure(title: "Vertrek", value: Dutch.clock(status.startedAt))
                    } else {
                        Figure(title: "Laatste rit", value: snapshot.last.map { Dutch.day($0.endedAt) } ?? "–")
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct CarCircularView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let range = snapshot.status?.rangeKm ?? snapshot.car?.rangeKm
        ZStack {
            AccessoryWidgetBackground()
            if let level = snapshot.car?.tankLevel {
                Gauge(value: min(1, max(0, level))) {
                    Image(systemName: "fuelpump.fill")
                } currentValueLabel: {
                    Text(range.map(String.init) ?? "–")
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                VStack(spacing: 0) {
                    Image(systemName: "fuelpump.fill").font(.caption)
                    Text(range.map(String.init) ?? "–").font(.headline).monospacedDigit().minimumScaleFactor(0.6)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(range.map { "Geschat bereik \($0) kilometer" } ?? "Bereik onbekend")
    }
}

struct CarRectangularView: View {
    let snapshot: WidgetSnapshot
    let now: Date
    var isStale = false

    var body: some View {
        let ride = RideSummary(snapshot, isStale: isStale), car = CarFigures(snapshot, now: now)
        VStack(alignment: .leading, spacing: 1) {
            Label(snapshot.status == nil ? "\(ride.title) \(ride.value)" : ride.title, systemImage: ride.symbol)
                .font(.headline).widgetAccentable()
            Text(snapshot.status != nil && isStale ? ride.detail : "Bereik \(car.range)")
            Text("\(car.dueTitle): \(car.due)")
        }
        .font(.caption)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct CarInlineView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        if let status = snapshot.status {
            Label(status.headline(), systemImage: status.symbol)
        } else if let range = snapshot.car?.rangeKm {
            Label("Bereik ±\(Dutch.number(Double(range))) km", systemImage: "fuelpump.fill")
        } else {
            Label("Polo Pilot", systemImage: "car.side.fill")
        }
    }
}
