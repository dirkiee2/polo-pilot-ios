import Foundation
import Observation
import PoloCore
import UserNotifications

/// Haalt de voertuigkaart en terugroepacties bij de RDW en bewaart ze in `voertuig.json`, zodat ze ook
/// zonder internet te zien zijn. Niet in de back-up, want opnieuw op te halen.
@MainActor
@Observable
final class VehicleService {
    private(set) var details: VehicleDetails?
    private(set) var isBusy = false
    var message: String?

    private let file: URL
    /// Voor tests te vervangen.
    @ObservationIgnored var download: @Sendable (URL) async throws -> Data = { try await VehicleService.fetch($0) }
    @ObservationIgnored var notify: (String) -> Void = { VehicleService.post($0) }

    init(folder: URL) {
        file = folder.appending(path: "voertuig.json")
        load()
    }

    private func load() {
        details = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(VehicleDetails.self, from: $0) }
    }

    /// Alleen de gegevens die bij dit kenteken horen.
    func details(for plate: String) -> VehicleDetails? {
        details?.plate == LicensePlate.normalized(plate) ? details : nil
    }

    /// Bij een ander (volledig) kenteken vervallen de oude gegevens. Halverwege het typen gebeurt er niets.
    func plateChanged(to plate: String) {
        guard let stored = details?.plate, stored != LicensePlate.normalized(plate),
              plate.isEmpty || LicensePlate.isValid(plate) else { return }
        try? FileManager.default.removeItem(at: file)
        details = nil
        message = nil
    }

    /// De maandcontrole bij het openen van de app. Alleen als de gebruiker die zelf heeft aangezet.
    func checkIfDue(using controller: TripController) async {
        if details == nil { load() }
        guard controller.settings.checksRDWMonthly, RDW.isDue(details(for: controller.car.plate), now: Date()) else { return }
        await refresh(using: controller)
    }

    func refresh(using controller: TripController) async {
        let plate = controller.car.plate
        guard !isBusy, LicensePlate.isValid(plate) else { return }
        isBusy = true
        defer { isBusy = false }
        message = nil

        let download = download
        async let registration = Self.answer(download, RDW.url(.registration, plate: plate))
        async let fuel = Self.answer(download, RDW.url(.fuel, plate: plate))
        async let status = Self.answer(download, RDW.url(.status, plate: plate))
        var answers = await RDW.Answers(registration: registration, fuel: fuel, status: status)
        // De uitleg hangt af van de codes, dus die volgt daarna.
        let codes = RDW.codes(status: answers.status)
        async let actions = Self.answer(download, RDW.url(.actions, codes: codes))
        async let risks = Self.answer(download, RDW.url(.risks, codes: codes))
        answers.actions = await actions
        answers.risks = await risks

        // Tijdens het wachten kan het kenteken zijn gewijzigd.
        guard LicensePlate.normalized(controller.car.plate) == LicensePlate.normalized(plate) else { return }
        let old = details(for: plate)
        switch RDW.combine(answers, plate: plate, previous: old, now: Date()) {
        case .unreachable:
            message = "De RDW is nu niet bereikbaar. Probeer het later opnieuw."
        case .unknownPlate:
            message = "De RDW kent dit kenteken niet."
        case .details(let new, let isComplete):
            do {
                try save(new)
            } catch {
                message = "Opslaan lukt niet. Controleer de vrije ruimte op je iPhone."
                return
            }
            apply(new, to: controller)
            if !isComplete { message = "Niet alles kon worden opgehaald. Wat ontbreekt, is van de vorige keer of onbekend." }
            if let news = RDW.news(from: old, to: new) { notify(news) }
        }
    }

    private func save(_ new: VehicleDetails) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(new).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        details = new
    }

    private func apply(_ details: VehicleDetails, to controller: TripController) {
        var car = controller.car
        car.plate = LicensePlate.formatted(car.plate)
        if let due = details.inspectionDue { car.inspectionDue = due }
        if let open = details.hasOpenRecall { car.hasRecall = open }
        car.factoryConsumption = details.factoryConsumption
        car.factoryPlate = details.factoryConsumption == nil ? nil : details.plate
        controller.save(car)
    }

    private nonisolated static func answer(_ download: @Sendable (URL) async throws -> Data, _ url: URL?) async -> Data? {
        guard let url else { return nil }
        return try? await download(url)
    }

    private nonisolated static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private static func post(_ body: String) {
        let content = UNMutableNotificationContent()
        content.title = "Nieuws van de RDW"
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "rdw-nieuws", content: content, trigger: nil))
    }

    #if DEBUG
    func loadDemo(_ demo: VehicleDetails?) { details = demo }
    #endif
}
