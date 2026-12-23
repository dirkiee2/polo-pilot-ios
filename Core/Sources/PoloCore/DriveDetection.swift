import Foundation

/// Lijkt het op rijden terwijl er geen rit loopt? Alleen voor een voorstel: je kunt ook in de trein zitten.
public enum DriveDetection {
    static let minimumSpeed = 8.0
    static let minimumMeters = 1000.0
    static let maximumAge: TimeInterval = 120
    public static let quietSeconds: TimeInterval = 2 * 3600

    public static func shouldSuggest(_ sample: GeoSample, lastArrival: Place?, lastSuggestion: Date?, now: Date) -> Bool {
        // Een oude positie zegt niets over nu. Grote verplaatsingen zijn grof, dus geen strenge eis aan de nauwkeurigheid.
        guard sample.accuracy >= 0, now.timeIntervalSince(sample.time) < maximumAge,
              lastSuggestion.map({ now.timeIntervalSince($0) >= quietSeconds }) ?? true else { return false }
        if let speed = sample.speed, speed > minimumSpeed { return true }
        guard let lastArrival, lastArrival.hasLocation else { return false }
        let from = GeoSample(time: now, latitude: lastArrival.latitude, longitude: lastArrival.longitude, accuracy: 0, speed: nil)
        return from.meters(to: sample) - sample.accuracy > minimumMeters
    }
}
