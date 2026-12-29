import Foundation
import Observation
import UIKit
import UserNotifications
import GameKit

// Port of Android 1.1 `notify/ReminderWorker` and the scheduling in `MainActivity.onStop`. When the
// player leaves the app, three reminders are queued for 18:00 local time, 1, 3 and 7 days later:
// "daily" (the daily reward is waiting), "comeback3" and "comeback7". Android builds the text when
// the reminder fires. iOS needs it when the reminder is queued, so it is worked out for the day the
// reminder will fire. Coming back to the app removes the queued reminders, the way Android's worker
// drops a daily reminder once the reward has been claimed.

/// One reminder that is ready to queue.
struct ReminderPlan: Equatable {
    let kind: String
    let fireDate: Date
    let title: String
    let body: String
    var identifier: String { Reminders.idPrefix + kind }
}

enum Reminders {
    /// Android tags the work "reminder_" + kind.
    static let idPrefix = "reminder_"
    /// Kinds and how many days after leaving each one fires (Android `rv1.a` and `MainActivity.onStop`).
    static let kinds: [(kind: String, days: Int)] = [("daily", 1), ("comeback3", 3), ("comeback7", 7)]
    static var identifiers: [String] { kinds.map { idPrefix + $0.kind } }
    /// Local hour every reminder fires at (Android `rv1.b`: Calendar HOUR_OF_DAY 18).
    static let hour = 18

    /// Android `rv1.b(days, now)`: `days` ahead at 18:00:00.000 local time, pushed on by a day
    /// until it is later than `now`.
    static func fireDate(days: Int, from now: Date, calendar: Calendar = .current) -> Date {
        var d = calendar.date(byAdding: .day, value: days, to: now) ?? now
        d = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d) ?? d
        while d <= now {
            d = calendar.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86_400)
        }
        return d
    }

    /// The reminders to queue when the player leaves the app now, with the same text as Android's
    /// `ReminderWorker`. The daily reminder is left out when there would be no reward to claim
    /// on that day.
    static func plan(progress: Progress, now: Date = Date(), calendar: Calendar = .current) -> [ReminderPlan] {
        var out: [ReminderPlan] = []
        for (kind, days) in kinds {
            let at = fireDate(days: days, from: now, calendar: calendar)
            switch kind {
            case "daily":
                let day = progress.dailyDay(Int64(Days.epochDay(at)))
                if day == 0 { continue }
                let coins = Progress.DAILY_REWARDS[day - 1]
                out.append(ReminderPlan(kind: kind, fireDate: at, title: "Your daily reward is ready! 🎁",
                                        body: "Day \(day): \(coins) coins are waiting. Keep your streak rolling!"))
            case "comeback3":
                out.append(ReminderPlan(kind: kind, fireDate: at, title: "Your ball misses you! 🏝️",
                                        body: "Level \(progress.currentLevel) is waiting. Can you roll it with 3 stars?"))
            default:
                out.append(ReminderPlan(kind: kind, fireDate: at, title: "The lagoon is calling 🌴",
                                        body: "Jump back into level \(progress.currentLevel). New balls are waiting in the shop."))
            }
        }
        return out
    }
}

/// Notification permission and the queued reminders. The Settings screen reads `systemAllowed` to
/// tell "turned off here" apart from "turned off in iPhone Settings".
@MainActor
@Observable
final class ReminderCenter {
    /// Last permission state read from the system (`.notDetermined` until the first read).
    private(set) var status: UNAuthorizationStatus = .notDetermined

    var systemAllowed: Bool { status == .authorized || status == .provisional || status == .ephemeral }

    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    /// Reads the permission state again (on launch, on return to the app, when Settings opens).
    func refreshStatus() async {
        status = await center.notificationSettings().authorizationStatus
    }

    /// Shows the system permission prompt if it has never been answered. Returns whether
    /// notifications are allowed.
    @discardableResult
    func requestPermission() async -> Bool {
        await refreshStatus()
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshStatus()
        }
        return systemAllowed
    }

    /// Opens this app's notification page in iPhone Settings (Android `qu0.F`: APP_NOTIFICATION_SETTINGS).
    func openSystemSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    /// The player left the app: replace the queued reminders (Android `cancelAllWorkByTag` then enqueue).
    func scheduleOnLeave(settings: Settings, progress: Progress) {
        let plans = settings.notifications ? Reminders.plan(progress: progress) : []
        center.removePendingNotificationRequests(withIdentifiers: Reminders.identifiers)
        guard !plans.isEmpty else { return }
        Task { await queue(plans) }
    }

    /// Queues `plans` when notifications are allowed. Returns how many were queued.
    @discardableResult
    func queue(_ plans: [ReminderPlan]) async -> Int {
        let center = self.center
        let s = await center.notificationSettings().authorizationStatus
        guard s == .authorized || s == .provisional || s == .ephemeral else { return 0 }
        var n = 0
        for p in plans {
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = p.body
            content.sound = .default
            content.threadIdentifier = "reminders"
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: p.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: p.identifier, content: content, trigger: trigger))
                n += 1
            } catch {}
        }
        return n
    }

    /// The player is back (or turned notifications off): drop every queued reminder.
    func cancelAll() {
        center.removePendingNotificationRequests(withIdentifiers: Reminders.identifiers)
    }
}
