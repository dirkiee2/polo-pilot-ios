import Foundation
import PoloCore
import UserNotifications

/// Lokale meldingen voor APK en onderhoud. Blijft van de andere meldingen af.
@MainActor
enum GarageNotifications {
    /// Wat er nu gepland hoort te staan. Onthoudt het moment van de kilometermelding, zodat die niet elke dag terugkomt.
    static func plan(car: Car, odometer: Int?, settings: Settings, now: Date, calendar: Calendar = .current) -> [GarageReminder] {
        let planned = settings.kmReminderTarget == car.serviceKm ? settings.kmReminderDate : nil
        let reminders = GarageReminders.upcoming(car: car, odometer: odometer, kmPlanned: planned, now: now, calendar: calendar)
        if let km = reminders.first(where: { $0.id == GarageReminders.kmReminderID }) {
            settings.kmReminderTarget = car.serviceKm
            settings.kmReminderDate = km.date
        }
        return reminders
    }

    static func schedule(_ reminders: [GarageReminder]) {
        let center = UNUserNotificationCenter.current()
        // Een melding met hetzelfde id vervangt de oude; alleen wat vervalt gaat weg.
        let planned = Set(reminders.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: GarageReminders.allIDs.filter { !planned.contains($0) })
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            center.add(UNNotificationRequest(identifier: reminder.id, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }

    static func cancel(settings: Settings) {
        settings.kmReminderTarget = nil
        settings.kmReminderDate = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: GarageReminders.allIDs)
    }
}
