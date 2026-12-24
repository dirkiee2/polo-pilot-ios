import PoloCore
import SwiftUI

/// Waar de kilometerstanden niet op elkaar aansluiten, met per punt wat je eraan kunt doen.
struct OdometerCheckScreen: View {
    @Environment(TripController.self) private var controller
    @State private var issues: [OdometerIssue] = []
    @State private var proposal: Trip?

    var body: some View {
        List {
            ForEach(issues) { issue in
                Section(title(issue)) {
                    Text(explanation(issue))
                    links(issue)
                    if let trip = OdometerCheck.fill(issue) {
                        Button("Vul aan met een rit", systemImage: "plus.circle") { proposal = trip }
                    }
                }
            }
        }
        .overlay {
            if issues.isEmpty {
                ContentUnavailableView("Alles sluit aan", systemImage: "checkmark.circle", description: Text("Je kilometerstanden kloppen met elkaar."))
            }
        }
        .nightBackground()
        .navigationTitle("Sluitcontrole")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: controller.trips, initial: true) { check() }
        .onChange(of: controller.refuels) { check() }
        .onChange(of: controller.car) { check() }
        .sheet(item: $proposal) { AddTripSheet($0) }
    }

    private func check() {
        issues = OdometerCheck.issues(trips: controller.trips, refuels: controller.refuels, car: controller.car,
                                      activeSince: controller.active?.trip.startedAt)
    }

    @ViewBuilder
    private func links(_ issue: OdometerIssue) -> some View {
        if issue.kind == .decreasing {
            NavigationLink("Bekijk de rit", value: LogRoute.trip(issue.fromTripID))
        } else {
            NavigationLink("Bekijk de rit ervoor", value: LogRoute.trip(issue.fromTripID))
            // Na de laatste rit kan alleen een tankbeurt of meting komen.
            if issue.toTripID != issue.fromTripID { NavigationLink("Bekijk de rit erna", value: LogRoute.trip(issue.toTripID)) }
        }
    }

    private func title(_ issue: OdometerIssue) -> String {
        switch issue.kind {
        case .gap(let km): "\(km) km ontbreekt"
        case .overlap(let km): "\(km) km te weinig"
        case .decreasing: "Eindstand te laag"
        }
    }

    private func explanation(_ issue: OdometerIssue) -> String {
        let from = "\(Dutch.day(issue.fromDate)) om \(Dutch.clock(issue.fromDate))"
        let to = "\(Dutch.day(issue.toDate)) om \(Dutch.clock(issue.toDate))"
        let first = Dutch.number(Double(issue.fromOdometer)), second = Dutch.number(Double(issue.toOdometer))
        return switch issue.kind {
        case .gap:
            "Tussen \(from) en \(to) is meer gereden dan in je ritten staat. De stand ging van \(first) naar \(second) km."
        case .overlap:
            "De stand van \(first) km (tot \(from)) en die van \(second) km (vanaf \(to)) passen niet bij de ritten ertussen. Controleer beide ritten."
        case .decreasing:
            "Bij de rit van \(from) is de eindstand (\(second) km) lager dan de beginstand (\(first) km)."
        }
    }
}
