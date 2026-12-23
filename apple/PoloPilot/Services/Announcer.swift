import AVFoundation
import UserNotifications

/// Spreekt meldingen uit via de autospeakers en stuurt gewone meldingen naar de iPhone.
@MainActor
final class Announcer: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private static let breakID = "pauze"
    private static let renewalID = "verversen"
    private static let gpsID = "gps"
    /// Meldingen van deze soort krijgen de knop *Start rit*.
    nonisolated static let driveCategory = "rijden"
    nonisolated static let startAction = "start"
    nonisolated static let testID = "test"

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    @discardableResult
    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func speak(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        // Zet muziek kort zachter, zoals navigatie dat doet.
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "nl-NL")
        synthesizer.speak(utterance)
    }

    func notify(_ title: String, _ body: String, id: String) {
        send(title, body, id: id, trigger: nil)
    }

    /// Vangnet als de app zelf onverhoopt is gestopt. Loopt de app, dan is de gesproken melding eerder.
    func scheduleBreak(at date: Date?) {
        cancelBreak()
        guard let seconds = date?.addingTimeInterval(90).timeIntervalSinceNow, seconds > 1 else { return }
        send("Tijd voor een pauze", "Zoek een rustige plek om even te stoppen.", id: Self.breakID,
             trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
    }

    /// Vraagt op tijd om de app te openen, want iOS haalt een Live Activity na 8 uur weg.
    func scheduleRenewal(after seconds: TimeInterval?) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.renewalID])
        guard let seconds else { return }
        send("Ververs CarPlay bij je volgende stop", "Open Polo Pilot even, dan blijft je rit in beeld.", id: Self.renewalID,
             trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
    }

    /// Wordt ingetrokken zodra de eerste GPS-meting binnen is.
    func scheduleGPSWarning(after seconds: TimeInterval) {
        send("Rit loopt, maar GPS staat stil", "Tik om de route op te nemen.", id: Self.gpsID,
             trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
    }

    func cancelGPSWarning() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.gpsID])
    }

    func suggestDrive() {
        send("Rij je?", "Tik om je rit op te nemen.", id: "rijd-je", category: Self.driveCategory, trigger: nil)
    }

    func cancelBreak() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.breakID])
    }

    private func send(_ title: String, _ body: String, id: String, category: String = "", trigger: UNNotificationTrigger?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

extension Announcer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.synthesizer.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
