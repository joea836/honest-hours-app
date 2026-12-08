import Foundation
import ScreenModels
import UserNotifications

/// Keeps the notifications waiting on the phone in step with the reminder settings.
/// Everything stays on the phone: these are local notifications, nothing is sent anywhere.
enum ReminderScheduler {
    enum Permission {
        case allowed
        case denied
        case notAsked
    }

    /// Whether the phone lets this app show notifications.
    static func permission() async -> Permission {
        // Tests never touch the phone's real notifications, and never raise the system question.
        if AppLaunch.usesTemporaryStore { return .allowed }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .allowed
        case .denied:
            return .denied
        case .notDetermined:
            return .notAsked
        @unknown default:
            return .notAsked
        }
    }

    /// Asks only when a reminder is first turned on, and only if the phone has not been asked before.
    static func permissionAfterAsking() async -> Permission {
        let current = await permission()
        guard current == .notAsked else { return current }
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        return granted ? .allowed : .denied
    }

    /// Replaces this app's waiting notifications with exactly what the settings ask for now.
    static func refresh(settings: ReminderSettings, running: [RunningShift], now: Date, locale: Locale) async {
        guard !AppLaunch.usesTemporaryStore else { return }
        let center = UNUserNotificationCenter.current()

        var planned: [PlannedReminder] = []
        if settings.needsPermission, await permission() == .allowed {
            planned = ReminderPlan.plan(settings: settings, running: running, now: now, locale: locale)
        }
        let wanted = Set(planned.map(\.id))

        // Clear the ones that are no longer wanted. Adding one with the same name replaces the old one.
        let waiting = await center.pendingNotificationRequests().map(\.identifier)
        let stale = waiting.filter { isOurs($0) && !wanted.contains($0) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }

        // The app is open, so an old "Still clocked in?" has done its job.
        let shown = await center.deliveredNotifications().map(\.request.identifier)
        let seen = shown.filter { $0.hasPrefix(ReminderPlan.stillClockedInPrefix) }
        if !seen.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: seen)
        }

        for reminder in planned {
            // A newer change has started its own pass: leave the rest to that one.
            guard !Task.isCancelled else { return }
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: reminder.id,
                content: content,
                trigger: trigger(reminder.trigger, now: now)
            )
            try? await center.add(request)
        }
    }

    private static func isOurs(_ identifier: String) -> Bool {
        identifier.hasPrefix(ReminderPlan.stillClockedInPrefix) || identifier.hasPrefix(ReminderPlan.logHoursPrefix)
    }

    private static func trigger(_ trigger: PlannedReminder.Trigger, now: Date) -> UNNotificationTrigger {
        switch trigger {
        case .at(let moment):
            // Counted from now, so it lands at the right moment whatever the phone's clock is set to show.
            return UNTimeIntervalNotificationTrigger(timeInterval: max(1, moment.timeIntervalSince(now)), repeats: false)
        case .weekly(let weekday, let minuteOfDay):
            var when = DateComponents()
            when.weekday = weekday
            when.hour = minuteOfDay / 60
            when.minute = minuteOfDay % 60
            return UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        }
    }
}
