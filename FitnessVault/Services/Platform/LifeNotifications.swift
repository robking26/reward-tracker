import Foundation
import UserNotifications

/// Handles taps and actions on 75 Hard reminders: mark a task done, remind me in an hour, or open the right screen.
@MainActor
final class LifeNotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LifeNotificationHandler()

    weak var life: LifeModel?

    /// Registers the actions and becomes the notification centre's delegate. Call once at launch.
    func install() {
        let done = UNNotificationAction(identifier: ReminderCategory.doneAction, title: "Mark done", options: [])
        let later = UNNotificationAction(identifier: ReminderCategory.laterAction, title: "Remind me in an hour", options: [])
        let openToday = UNNotificationAction(identifier: ReminderCategory.openAction, title: "Open today's plan", options: [.foreground])
        let open = UNNotificationAction(identifier: ReminderCategory.openAction, title: "Open", options: [.foreground])
        let openProject = UNNotificationAction(identifier: ReminderCategory.openAction, title: "Open the project", options: [.foreground])
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([
            UNNotificationCategory(identifier: ReminderCategory.task, actions: [done, later, openToday], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: ReminderCategory.general, actions: [later, open], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: ReminderCategory.project, actions: [openProject, later], intentIdentifiers: [], options: []),
        ])
        center.delegate = self
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let request = response.notification.request
        var info: [String: String] = [:]
        for (key, value) in request.content.userInfo {
            if let key = key as? String, let value = value as? String { info[key] = value }
        }
        let identifier = request.identifier
        let title = request.content.title
        let body = request.content.body
        let category = request.content.categoryIdentifier
        Task { @MainActor in
            self.handle(action: action, info: info, identifier: identifier, title: title, body: body, category: category)
            completionHandler()
        }
    }

    private func handle(action: String, info: [String: String], identifier: String, title: String, body: String, category: String) {
        switch action {
        case ReminderCategory.doneAction:
            if let id = info["task"], let task = ProjectCatalogue.task(id) { life?.complete(task) }
        case ReminderCategory.laterAction:
            snooze(identifier: identifier, title: title, body: body, category: category, info: info)
        case UNNotificationDismissActionIdentifier:
            break
        default:
            // A tap on the notification or one of the Open actions.
            if let url = info["url"].flatMap(URL.init(string:)) { AppRouter.shared.open(url) }
        }
    }

    /// The same reminder again in an hour. Re-planning later leaves it alone (it has its own identifier).
    private func snooze(identifier: String, title: String, body: String, category: String, info: [String: String]) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = info
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 60 * 60, repeats: false)
        let request = UNNotificationRequest(identifier: "snoozed." + identifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    @discardableResult
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
}
