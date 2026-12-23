import UserNotifications

extension TripController: UNUserNotificationCenterDelegate {
    /// Moet bij het starten van de app, anders komt een tik op de knop niet aan.
    func registerNotificationActions() {
        let start = UNNotificationAction(identifier: Announcer.startAction, title: "Start rit", options: [])
        let category = UNNotificationCategory(identifier: Announcer.driveCategory, actions: [start], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
        UNUserNotificationCenter.current().delegate = self
    }

    /// Alleen de testmelding verschijnt ook met de app in beeld.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        let isTest = notification.request.identifier == Announcer.testID
        completionHandler(isTest ? [.banner, .sound] : [])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        // Een tik op de melding zelf telt ook: daar staat "Tik om je rit op te nemen".
        let wantsStart = response.notification.request.content.categoryIdentifier == Announcer.driveCategory
            && response.actionIdentifier != UNNotificationDismissActionIdentifier
        Task { @MainActor in
            if wantsStart {
                logbook.log("rit gestart vanuit melding")
                startAutomatically()
                await settle()
            }
            completionHandler()
        }
    }
}
