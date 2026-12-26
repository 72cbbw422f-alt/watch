import Foundation
import UserNotifications

enum PremiereNotificationError: LocalizedError {
    case reminderTooLate
    case permissionDenied
    case invalidLeadDays

    var errorDescription: String? {
        switch self {
        case .reminderTooLate:
            "The reminder date has already passed. Choose a later release date."
        case .permissionDenied:
            "Notifications are disabled for WATCHLIST. Enable them in iPhone Settings."
        case .invalidLeadDays:
            "The reminder has an invalid number of days before release."
        }
    }
}

/// Pure date calculation shared by notification scheduling and unit tests.
enum PremiereNotificationSchedule {
    static func scheduledDate(
        premiereDate: Date,
        leadDays: Int,
        now: Date = .now,
        calendar: Calendar = .current
    ) throws -> Date {
        guard [0, 1, 7].contains(leadDays) else {
            throw PremiereNotificationError.invalidLeadDays
        }

        let reminderDate = calendar.date(
            byAdding: .day,
            value: -leadDays,
            to: premiereDate
        ) ?? premiereDate
        // Reminder lead time determines the calendar day; delivery is date-based,
        // not tied to a fixed morning hour.
        let scheduledDate = calendar.startOfDay(for: reminderDate)

        guard scheduledDate > now else {
            throw PremiereNotificationError.reminderTooLate
        }
        return scheduledDate
    }

    static func dateComponents(for scheduledDate: Date, calendar: Calendar = .current) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute], from: scheduledDate)
    }
}

/// Delivers local notifications while Watchlist is in the foreground.
/// Without this delegate iOS may schedule a reminder correctly but suppress its
/// presentation while the app is open.
private final class PremiereNotificationPresentationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

enum PremiereNotificationService {
    private static let presentationDelegate = PremiereNotificationPresentationDelegate()

    static func installForegroundPresentation() {
        UNUserNotificationCenter.current().delegate = presentationDelegate
    }

    static func schedule(_ reminder: PremiereReminder) async throws {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let authorized: Bool

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            authorized = true
        case .notDetermined:
            authorized = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        case .denied:
            authorized = false
        @unknown default:
            authorized = false
        }

        guard authorized else {
            // The reminder may already have had a pending request under this
            // stable identifier. If permission was revoked, remove that stale
            // request so an edited reminder cannot later deliver its old date.
            center.removePendingNotificationRequests(withIdentifiers: [reminder.notificationID])
            throw PremiereNotificationError.permissionDenied
        }
        try await addNotification(for: reminder, using: center)
    }

    /// Restores an imported reminder only when notification permission already exists.
    /// Import never triggers a permission prompt.
    static func scheduleIfAuthorized(_ reminder: PremiereReminder) async throws -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            do {
                try await addNotification(for: reminder, using: center)
                return true
            } catch PremiereNotificationError.reminderTooLate {
                // A revised premiere date can move the selected lead-time day
                // into the past. Keep the saved reminder date accurate, but
                // remove its obsolete pending notification instead of failing
                // the entire calendar reconciliation.
                center.removePendingNotificationRequests(withIdentifiers: [reminder.notificationID])
                return false
            }
        case .notDetermined, .denied:
            // Remove any stale request when permission is unavailable.
            // Otherwise a previously scheduled date could fire if permission is enabled later.
            center.removePendingNotificationRequests(withIdentifiers: [reminder.notificationID])
            return false
        @unknown default:
            center.removePendingNotificationRequests(withIdentifiers: [reminder.notificationID])
            return false
        }
    }

    private static func addNotification(
        for reminder: PremiereReminder,
        using center: UNUserNotificationCenter
    ) async throws {
        let scheduledDate = try PremiereNotificationSchedule.scheduledDate(
            premiereDate: reminder.premiereDate,
            leadDays: reminder.leadDays
        )
        let components = PremiereNotificationSchedule.dateComponents(for: scheduledDate)

        let content = UNMutableNotificationContent()
        content.title = "Upcoming Release"
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US")
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .none
        content.body = "\(reminder.title) premieres on \(dateFormatter.string(from: reminder.premiereDate))."
        content.sound = WatchlistNotificationPreferences.sound ? .default : nil

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
            identifier: reminder.notificationID,
            content: content,
            trigger: trigger
        )
        try await center.add(request)
    }

    static func cancel(_ reminder: PremiereReminder) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [reminder.notificationID]
        )
    }
}
