import PoloCore
import SwiftUI
import WidgetKit

extension TripStatus {
    var symbol: String {
        if isPaused { return "cup.and.saucer.fill" }
        return switch alert {
        case .lowRange, .stopTooFar: "fuelpump.fill"
        case .breakDue: "cup.and.saucer.fill"
        case nil: "road.lanes"
        }
    }

    var accent: Color { alert != nil && !isPaused ? .warning : .pilot }

    /// Kilometers en bereik op één regel, altijd als schatting herkenbaar.
    var detail: String {
        [kmText, rangeText.map { "bereik \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Het smalle formaat dat CarPlay en de Apple Watch gebruiken.
struct CompactTripView: View {
    let status: TripStatus
    var isStale = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: status.symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(status.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.headline())
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(isStale ? "Stand van \(Dutch.clock(status.updatedAt))" : status.detail)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        // CarPlay blijft donker, welk thema je ook kiest.
        .environment(\.colorScheme, .dark)
    }
}

struct LockScreenTripView: View {
    let status: TripStatus
    var isStale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(status.headline(), systemImage: status.symbol)
                    .font(.title3.bold())
                    .foregroundStyle(status.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Button(intent: SetBreakIntent(paused: !status.isPaused)) {
                    Text(status.isPaused ? "Verder" : "Pauze").font(.subheadline.bold())
                }
                .tint(.pilot)
            }
            HStack(alignment: .top) {
                Metric(title: "Gereden", value: status.kmText)
                Spacer()
                Metric(title: "Bereik, schatting", value: status.rangeText ?? "–")
                if let stop = status.stopKm {
                    Spacer()
                    Metric(title: status.stopName ?? "Tot de stop", value: "\(stop) km")
                }
            }
            if isStale {
                Text("Stand van \(Dutch.clock(status.updatedAt))").font(.caption).foregroundStyle(.white.opacity(0.85))
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .environment(\.colorScheme, .dark)
    }
}

struct Metric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Color.muted)
            Text(value).font(.headline).monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

struct TripWidgetView: View {
    let snapshot: WidgetSnapshot
    var isStale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let status = snapshot.status {
                Image(systemName: status.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(status.accent)
                    .accessibilityHidden(true)
                Text(status.headline())
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(isStale ? "Stand van \(Dutch.clock(status.updatedAt))" : status.rangeText.map { "Bereik \($0)" } ?? status.kmText)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Button(intent: SetBreakIntent(paused: !status.isPaused)) {
                    Text(status.isPaused ? "Verder" : "Pauze")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                }
                .tint(.pilot)
            } else {
                Image(systemName: "road.lanes").font(.title2.weight(.semibold)).foregroundStyle(Color.pilot)
                Spacer()
                Text("Geen rit").font(.headline)
                if let last = snapshot.last {
                    Text("Laatste: \(Dutch.number(last.km)) km").font(.subheadline)
                    Text(Dutch.day(last.endedAt)).font(.caption).foregroundStyle(.white.opacity(0.8))
                } else {
                    Text("Start in de app").font(.subheadline)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Deze widget staat ook in CarPlay en blijft daarom donker.
        .environment(\.colorScheme, .dark)
    }
}
