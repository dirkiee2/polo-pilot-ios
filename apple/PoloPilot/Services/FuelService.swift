import CoreLocation
import Foundation
import Observation
import PoloCore

/// Haalt tankprijzen op, alleen als de gebruiker daarom vraagt.
@MainActor
@Observable
final class FuelService {
    private(set) var stations: [FuelStation] = []
    private(set) var fetchedAt: Date?
    private(set) var sources: [FuelSource] = []
    private(set) var message: String?
    private(set) var isLoading = false

    /// Tankerkönig staat één aanvraag per minuut toe.
    func canRefresh(at now: Date) -> Bool {
        !isLoading && (fetchedAt.map { now.timeIntervalSince($0) >= 60 } ?? true)
    }

    func refresh(using controller: TripController) async {
        guard canRefresh(at: Date()) else { return }
        isLoading = true
        message = nil
        defer { isLoading = false }
        guard let location = await controller.currentLocation() else {
            message = "Je locatie is niet beschikbaar. Sta locatie toe in Instellingen."
            return
        }
        let latitude = location.coordinate.latitude, longitude = location.coordinate.longitude
        let covering = FuelSource.covering(latitude: latitude, longitude: longitude)
        guard !covering.isEmpty else {
            message = "Prijzen zijn er alleen voor Duitsland en Oostenrijk. Vul ze hieronder zelf in."
            return
        }
        let grade = controller.settings.grade, key = controller.settings.tankerkoenigKey
        var found: [FuelStation] = [], used: [FuelSource] = [], problems: [String] = []
        for source in covering {
            guard let url = source.url(latitude: latitude, longitude: longitude, grade: grade, key: key) else {
                problems.append("Voor Duitse prijzen is een Tankerkönig-sleutel nodig. Die vul je in bij Instellingen.")
                continue
            }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 15
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                found += try source.decode(data, grade: grade)
                used.append(source)
            } catch FuelError.refused(let reason) {
                problems.append("Tankerkönig weigert de aanvraag: \(reason)")
            } catch {
                problems.append("\(source == .austria ? "Oostenrijkse" : "Duitse") prijzen ophalen lukt nu niet.")
            }
        }
        if !used.isEmpty {
            stations = FuelSource.ranked(found)
            sources = used
            fetchedAt = Date()
            if stations.isEmpty { problems.append("Geen open stations met een prijs gevonden.") }
        }
        message = problems.isEmpty ? nil : problems.joined(separator: "\n")
    }

    #if DEBUG
    func loadDemo(_ demo: [FuelStation]) {
        stations = demo
        sources = [.austria]
        fetchedAt = Date()
    }
    #endif
}
