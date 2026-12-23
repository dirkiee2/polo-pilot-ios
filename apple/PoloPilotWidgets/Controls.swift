import AppIntents
import SwiftUI
import WidgetKit

struct StartTripControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "nl.polopilot.app.control.start") {
            ControlWidgetButton(action: StartTripControlIntent()) { Label("Start rit", systemImage: "play.fill") }
        }
        .displayName("Start rit")
        .description("Opent Polo Pilot en begint een rit.")
    }
}

struct RefuelControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "nl.polopilot.app.control.refuel") {
            ControlWidgetButton(action: RefuelControlIntent()) { Label("Getankt", systemImage: "fuelpump.fill") }
        }
        .displayName("Getankt")
        .description("Noteer een tankbeurt.")
    }
}

struct ParkingControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "nl.polopilot.app.control.parking") {
            ControlWidgetButton(action: ParkingControlIntent()) { Label("Parkeerplek", systemImage: "parkingsign") }
        }
        .displayName("Parkeerplek")
        .description("Bekijk waar je auto staat en vul etage en vak in.")
    }
}
