import PoloCore
import SwiftUI

struct VehicleCardScreen: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        Form {
            if LicensePlate.isValid(controller.car.plate) {
                let details = controller.vehicle.details(for: controller.car.plate)
                VehicleFetchSection()
                if let details {
                    VehicleDataSections(details: details)
                }
                MonthlyCheckSection()
            } else {
                NoPlateSection()
            }
            Section {
                NavigationLink(value: CarRoute.recalls) {
                    LabeledContent("Terugroepacties", value: controller.car.hasRecall ? "Open" : "")
                }
            }
        }
        .nightBackground()
        .navigationTitle("Voertuigkaart")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct NoPlateSection: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        Section {
            Text("Vul eerst je kenteken in. Dan kan de app de gegevens van je auto bij de RDW ophalen.")
            NavigationLink("Mijn auto") { CarSettings(car: controller.car) }
        }
    }
}

private struct VehicleFetchSection: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        let vehicle = controller.vehicle
        Section {
            Button("Haal gegevens op bij de RDW", systemImage: "arrow.down.circle") { Task { await vehicle.refresh(using: controller) } }
                .disabled(vehicle.isBusy)
            if vehicle.isBusy { ProgressView() }
            if let message = vehicle.message { Text(message).font(.subheadline) }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let date = vehicle.details(for: controller.car.plate)?.fetchedAt {
                    Text("Opgehaald op \(Dutch.day(date)) om \(Dutch.clock(date)). Bron: RDW open data.")
                }
                Text("Je kenteken blijft op deze iPhone en gaat alleen naar de RDW.")
            }
        }
    }
}

private struct VehicleDataSections: View {
    let details: VehicleDetails

    var body: some View {
        Section("Auto") {
            row("Merk", details.brand)
            row("Model", details.model)
            row("Kleur", details.color)
            row("Eerste toelating", details.firstAdmission.map { Dutch.day($0) })
            row("Brandstof", details.fuel)
            row("Vermogen", details.powerKW.map { "\(Dutch.number($0)) kW (\(Dutch.number($0 * 1.35962)) pk)" })
            row("Nieuwprijs", details.listPrice.map { Dutch.euro(Double($0), decimals: 0) })
        }
        Section("Papieren") {
            row("APK geldig tot", details.inspectionDue.map { Dutch.day($0) })
            row("Verzekerd (WA)", details.insured.map { $0 ? "Ja" : "Nee" })
            row("Oordeel kilometerstand", details.odometerVerdict)
        }
        Section("Gewicht en trekken") {
            row("Gewicht rijklaar", kilos(details.massReady))
            row("Aanhanger met rem", kilos(details.towBraked))
            row("Aanhanger zonder rem", kilos(details.towUnbraked))
        }
        Section {
            row("Emissieklasse", details.emissionCode)
            row("Uitstootnorm", details.emissionLevel)
            row("Verbruik (WLTP)", details.consumption.map { "\(Dutch.number($0, decimals: 1)) l/100 km" })
        } header: {
            Text("Uitstoot en verbruik")
        } footer: {
            Text("Het WLTP-verbruik is de fabrieksopgave. Zolang je nog geen eigen verbruik hebt, rekent de app daarmee.")
        }
    }

    private func row(_ title: String, _ value: String?) -> some View {
        LabeledContent(title, value: value ?? "onbekend")
    }

    private func kilos(_ value: Int?) -> String? { value.map { "\(Dutch.number(Double($0))) kg" } }
}

private struct MonthlyCheckSection: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        @Bindable var settings = controller.settings
        Section {
            Toggle("Controleer elke maand bij de RDW", isOn: $settings.checksRDWMonthly)
                .onChange(of: settings.checksRDWMonthly) { _, on in
                    guard on else { return }
                    Task {
                        _ = await controller.testPermission()
                        await controller.vehicle.checkIfDue(using: controller)
                    }
                }
        } footer: {
            Text("Bij het openen van de app, als de laatste keer meer dan 30 dagen geleden is. Je krijgt een melding bij een nieuwe terugroepactie of een andere APK-datum.")
        }
    }
}

struct RecallScreen: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        Form {
            if LicensePlate.isValid(controller.car.plate) {
                let details = controller.vehicle.details(for: controller.car.plate)
                summary(details)
                ForEach(details?.recalls ?? []) { RecallSection(recall: $0) }
                VehicleFetchSection()
            } else {
                NoPlateSection()
            }
            Section {
                Link(destination: RDW.registry) { Label("Open het terugroepregister van de RDW", systemImage: "safari") }
            }
        }
        .nightBackground()
        .navigationTitle("Terugroepacties")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func summary(_ details: VehicleDetails?) -> some View {
        Section {
            if let details, details.hasOpenRecall == true, details.openRecalls.isEmpty {
                Label("De RDW meldt een open terugroepactie, maar de uitleg ontbreekt. Kijk in het terugroepregister of bel je dealer.",
                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warning)
            } else if let details, let checked = details.recallsCheckedAt, details.openRecalls.isEmpty {
                Label("Geen open terugroepacties. Gecontroleerd op \(Dutch.day(checked)).", systemImage: "checkmark.circle.fill")
            } else if let details, let checked = details.recallsCheckedAt {
                Label("\(details.openRecalls.count == 1 ? "1 open terugroepactie" : "\(details.openRecalls.count) open terugroepacties"). Gecontroleerd op \(Dutch.day(checked)).",
                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warning)
            } else {
                Text("Nog niet gecontroleerd. Haal de gegevens op bij de RDW.")
            }
        }
    }
}

private struct RecallSection: View {
    let recall: Recall

    var body: some View {
        Section {
            LabeledContent("Status", value: recall.status ?? "onbekend")
            text("Wat is er mis", recall.defect)
            text("Gevolgen", recall.consequences)
            text("Mogelijk gevaar", recall.risk)
            text("Herstel", recall.remedy)
            if let date = recall.announcedAt { LabeledContent("Aangekondigd", value: Dutch.day(date)) }
            if let number = recall.dialNumber, let url = URL(string: "tel:\(number)") {
                Link(destination: url) { Label("Bel \(recall.phone ?? number)", systemImage: "phone.fill") }
            }
        } header: {
            Text(recall.isOpen ? "Open · \(recall.code)" : "Herstel gemeld · \(recall.code)")
        }
    }

    private func text(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(value ?? "onbekend")
        }
        .accessibilityElement(children: .combine)
    }
}
