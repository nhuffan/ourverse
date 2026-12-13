import Foundation
import Shared
import UserNotifications

/// P1 local daily reminder (D-014). Device-local preference in UserDefaults; one repeating local
/// notification with generic text (no names, diary content or answers), scheduled only while the shared
/// `DailyReminder` says the user is in an active space. Tapping it opens the Questions tab.
@MainActor
final class ReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    private static let enabledKey = "reminder.enabled"
    private static let hourKey = "reminder.hour"
    private static let minuteKey = "reminder.minute"
    private static let requestId = "ourverse.daily-reminder"

    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    /// Called with the reminder's deep link when the user taps it.
    var onOpen: ((URL) -> Void)?
    private var lastApplied: ReminderSettings?

    override init() {
        super.init()
        center.delegate = self
    }

    var settings: ReminderSettings {
        get {
            let hour = defaults.object(forKey: Self.hourKey) as? Int ?? Int(ReminderSettings.companion.DEFAULT_HOUR)
            return ReminderSettings.companion.restore(
                enabled: defaults.bool(forKey: Self.enabledKey),
                hour: Int32(hour),
                minute: Int32(defaults.integer(forKey: Self.minuteKey))
            )
        }
        set {
            defaults.set(newValue.enabled, forKey: Self.enabledKey)
            defaults.set(Int(newValue.hour), forKey: Self.hourKey)
            defaults.set(Int(newValue.minute), forKey: Self.minuteKey)
        }
    }

    /// Asks for notification permission (first time shows the system prompt). False if the user declined.
    func requestPermission() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    func permissionDenied() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    /// Schedules or cancels the reminder for the current preference and root state. Idempotent.
    func apply(root: RootState) {
        let s = settings
        guard DailyReminder.shared.shouldSchedule(settings: s, root: root) else {
            if lastApplied != nil || root != .loading {
                center.removePendingNotificationRequests(withIdentifiers: [Self.requestId])
                lastApplied = nil
            }
            return
        }
        if lastApplied == s { return }
        lastApplied = s
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Ourverse")
        content.body = String(localized: "Ghé qua trả lời câu hỏi hôm nay hoặc lưu một kỷ niệm nhé.")
        content.sound = .default
        content.userInfo = ["route": DailyReminder.shared.ROUTE]
        var time = DateComponents()
        time.hour = Int(s.hour)
        time.minute = Int(s.minute)
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        // Same identifier replaces the previous request, so a time change never leaves two reminders.
        center.add(UNNotificationRequest(identifier: Self.requestId, content: content, trigger: trigger))
    }

    // MARK: UNUserNotificationCenterDelegate
    // Completion-handler variants on purpose: the async variants finish off the main thread, and UIKit
    // then asserts while updating the app snapshot (crash a few seconds after tapping the reminder).
    // UNUserNotificationCenter calls its delegate on the main thread.

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let route = response.notification.request.content.userInfo["route"] as? String
        if let route, let url = URL(string: route) {
            MainActor.assumeIsolated { onOpen?(url) }
        }
        completionHandler()
    }
}
