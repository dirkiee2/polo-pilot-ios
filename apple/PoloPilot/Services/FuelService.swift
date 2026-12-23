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
            // Een oude lijst uit een ander land zou hier misleiden.
            (stations, sources, fetchedAt) = ([], [], nil)
            message = "Hier zijn geen prijzen. Die zijn er alleen voor Duitsland, Frankrijk, Italië en Oostenrijk. Vul ze hieronder zelf in."
            return
        }
        let grade = controller.settings.grade, key = controller.settings.tankerkoenigKey
        let reply = await FuelReply.gather(covering) { source in
            try await FuelDownload.stations(source, latitude: latitude, longitude: longitude, grade: grade, key: key)
        }
        var problems = reply.problems
        if !reply.sources.isEmpty {
            stations = reply.stations
            sources = reply.sources
            fetchedAt = Date()
            if stations.isEmpty { problems.append("Geen stations met een actuele prijs gevonden.") }
        }
        message = problems.isEmpty ? nil : problems.joined(separator: "\n")
    }

    #if DEBUG
    func loadDemo(_ demo: [FuelStation], sources demoSources: [FuelSource] = [.austria], message demoMessage: String? = nil) {
        stations = demo
        sources = demoSources
        message = demoMessage
        fetchedAt = Date()
    }
    #endif
}

/// Het ophalen zelf, buiten het hoofdscherm: de Italiaanse bestanden zijn enkele MB.
private enum FuelDownload {
    static func stations(_ source: FuelSource, latitude: Double, longitude: Double, grade: FuelGrade,
                         key: String) async throws -> [FuelStation] {
        let urls = source.urls(latitude: latitude, longitude: longitude, grade: grade, key: key)
        guard let first = urls.first else { throw FuelError.missingKey }
        // Alleen de landelijke Italiaanse bestanden worden bewaard. Ze veranderen één keer per dag.
        let keeps = source == .italy
        var answers: [Answer]
        if urls.count == 2 {
            async let one = answer(first, keeps: keeps)
            async let two = answer(urls[1], keeps: keeps)
            answers = try await [one, two]
        } else {
            answers = [try await answer(first, keeps: keeps)]
        }
        do {
            let found = try source.decode(answers.map(\.data), grade: grade, latitude: latitude, longitude: longitude)
            // Pas bewaren als het te lezen is.
            for item in answers {
                if let file = item.saveTo { try? item.data.write(to: file, options: .atomic) }
            }
            return found
        } catch {
            if keeps { urls.forEach { try? FileManager.default.removeItem(at: cacheFile($0)) } }
            throw error
        }
    }

    private struct Answer: Sendable {
        var data: Data
        var saveTo: URL?
    }

    private static func cacheFile(_ url: URL) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("brandstof-\(url.lastPathComponent)")
    }

    private static func answer(_ url: URL, keeps: Bool) async throws -> Answer {
        let file = cacheFile(url)
        if keeps,
           let saved = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(saved) < 86_400,
           let data = try? Data(contentsOf: file) {
            return Answer(data: data)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = keeps ? 30 : 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return Answer(data: data, saveTo: keeps ? file : nil)
    }
}
