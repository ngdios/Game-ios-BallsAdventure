import XCTest
import UserNotifications
import GameKit
@testable import BallsAdventure

/// Android 1.1 Settings screen: the new settings, reminder timing and text, and the contact e-mail link.
final class SettingsV11Tests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "BallsAdventureTests.settings11.\(UUID().uuidString)")!
    }

    private func settingsPrefs() -> Prefs { Prefs(name: "settings", defaults: defaults) }

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: settings

    func testNewSettingsDefaultLikeAndroid() {
        let s = SettingsRepository(prefs: settingsPrefs()).state
        XCTAssertTrue(s.notifications)
        XCTAssertFalse(s.notifPrompted)
        XCTAssertTrue(s.shareData)
    }

    func testOlderSaveKeepsEverythingAndGetsNewDefaults() {
        // a 1.0 save: no 1.1 keys, a stored graphics choice
        defaults.set(false, forKey: "settings.musicOn")
        defaults.set(Float(0.3), forKey: "settings.sfxVolume")
        defaults.set(2, forKey: "settings.quality")
        defaults.set(true, forKey: "settings.onboardingDone")
        let r = SettingsRepository(prefs: settingsPrefs())
        XCTAssertFalse(r.state.musicOn)
        XCTAssertEqual(r.state.sfxVolume, 0.3)
        XCTAssertEqual(r.state.quality, 2)
        XCTAssertTrue(r.state.onboardingDone)
        XCTAssertTrue(r.state.notifications)
        XCTAssertTrue(r.state.shareData)
        // changing a 1.1 setting leaves the older values as they were
        r.edit { $0.shareData = false }
        XCTAssertEqual(defaults.integer(forKey: "settings.quality"), 2)
        XCTAssertEqual(defaults.object(forKey: "settings.musicOn") as? Bool, false)
    }

    func testNewSettingsPersistUnderAndroidKeys() {
        let r = SettingsRepository(prefs: settingsPrefs())
        r.edit { $0.notifications = false; $0.notifPrompted = true; $0.shareData = false }
        XCTAssertEqual(defaults.object(forKey: "settings.notifications") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "settings.notifPrompted") as? Bool, true)
        XCTAssertEqual(defaults.object(forKey: "settings.shareData") as? Bool, false)
        let again = SettingsRepository(prefs: settingsPrefs()).state
        XCTAssertFalse(again.notifications)
        XCTAssertTrue(again.notifPrompted)
        XCTAssertFalse(again.shareData)
    }

    // MARK: reminder timing (Android rv1.b)

    func testRemindersFireAtSixPmDaysLater() {
        let morning = date(2026, 3, 10, 9, 30)
        XCTAssertEqual(Reminders.fireDate(days: 1, from: morning, calendar: cal), date(2026, 3, 11, 18))
        XCTAssertEqual(Reminders.fireDate(days: 3, from: morning, calendar: cal), date(2026, 3, 13, 18))
        XCTAssertEqual(Reminders.fireDate(days: 7, from: morning, calendar: cal), date(2026, 3, 17, 18))
        // late at night is still the next day's evening, not 18:00 the same day
        let late = date(2026, 3, 10, 23, 50)
        XCTAssertEqual(Reminders.fireDate(days: 1, from: late, calendar: cal), date(2026, 3, 11, 18))
        // month end
        XCTAssertEqual(Reminders.fireDate(days: 3, from: date(2026, 1, 30, 12), calendar: cal), date(2026, 2, 2, 18))
        // zero days ahead after 18:00 moves on to tomorrow
        XCTAssertEqual(Reminders.fireDate(days: 0, from: date(2026, 3, 10, 19), calendar: cal), date(2026, 3, 11, 18))
    }

    func testReminderPlanTextMatchesAndroid() {
        let now = date(2026, 5, 4, 10)
        let today = Int64(Days.epochDay(now))
        var p = Progress()
        p.currentLevel = 42
        p.dailyStreak = 2
        p.lastDailyDay = today // claimed today: tomorrow is day 3
        let plan = Reminders.plan(progress: p, now: now, calendar: cal)
        XCTAssertEqual(plan.map(\.kind), ["daily", "comeback3", "comeback7"])
        XCTAssertEqual(plan.map(\.identifier), ["reminder_daily", "reminder_comeback3", "reminder_comeback7"])
        XCTAssertEqual(plan[0].title, "Your daily reward is ready! 🎁")
        XCTAssertEqual(plan[0].body, "Day 3: 100 coins are waiting. Keep your streak rolling!")
        XCTAssertEqual(plan[1].title, "Your ball misses you! 🏝️")
        XCTAssertEqual(plan[1].body, "Level 42 is waiting. Can you roll it with 3 stars?")
        XCTAssertEqual(plan[2].title, "The lagoon is calling 🌴")
        XCTAssertEqual(plan[2].body, "Jump back into level 42. New balls are waiting in the shop.")
        XCTAssertEqual(plan[0].fireDate, date(2026, 5, 5, 18))
        XCTAssertEqual(plan[2].fireDate, date(2026, 5, 11, 18))
    }

    func testDailyReminderRestartsStreakWhenMissed() {
        let now = date(2026, 5, 4, 10)
        var p = Progress()
        p.dailyStreak = 5
        p.lastDailyDay = Int64(Days.epochDay(now)) - 1 // claimed yesterday, not today: tomorrow restarts at day 1
        let daily = Reminders.plan(progress: p, now: now, calendar: cal).first { $0.kind == "daily" }
        XCTAssertEqual(daily?.body, "Day 1: 50 coins are waiting. Keep your streak rolling!")
    }

    // MARK: contact

    func testContactLinkLikeAndroid() throws {
        let url = try XCTUnwrap(SettingsScreen.contactURL(version: "1.1", device: "Apple iPhone13,2, iOS 18.2"))
        XCTAssertEqual(url.scheme, "mailto")
        let s = url.absoluteString
        XCTAssertTrue(s.hasPrefix("mailto:store.ngdtechnolab@gmail.com?subject="))
        let comps = try XCTUnwrap(URLComponents(string: s))
        let items = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["subject"], "Balls Adventure v1.1 - Support")
        XCTAssertEqual(items["body"], "\n\n---\nDevice: Apple iPhone13,2, iOS 18.2")
        XCTAssertTrue(SettingsScreen.deviceLine().hasPrefix("Apple "))
    }

    // MARK: graphics

    /// Graphics AUTO / LOW / HIGH reaches the renderer; out-of-range stored values fall back into range.
    @MainActor
    func testGraphicsSettingDrivesRenderer() {
        let g = AppGraph.shared
        for q in 0...2 {
            g.applySettings(g.settings.state.copy(quality: q))
            XCTAssertEqual(g.controller.quality, q)
        }
        g.applySettings(g.settings.state.copy(quality: 7))
        XCTAssertEqual(g.controller.quality, 2)
        g.applySettings(g.settings.state)
    }

    func testGraphicsCaptions() {
        XCTAssertEqual(SettingsScreen.graphicsCaption(0), "Adjusts to keep the game smooth")
        XCTAssertEqual(SettingsScreen.graphicsCaption(1), "Smoothest: no water reflections")
        XCTAssertEqual(SettingsScreen.graphicsCaption(2), "Best looking: full reflections")
    }
}

/// Queues real reminders through the system. Skipped where this app may not post notifications.
final class ReminderQueueTests: XCTestCase {
    @MainActor
    func testRemindersReallyQueueAndCancel() async throws {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        try XCTSkipUnless(status == .authorized, "notifications not allowed on this device")
        let rc = ReminderCenter()
        var p = Progress()
        p.currentLevel = 7
        let plans = Reminders.plan(progress: p)
        let queued = await rc.queue(plans)
        XCTAssertEqual(queued, 3)
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Reminders.idPrefix) }
        XCTAssertEqual(Set(pending.map(\.identifier)), Set(Reminders.identifiers))
        for plan in plans {
            let req = try XCTUnwrap(pending.first { $0.identifier == plan.identifier })
            XCTAssertEqual(req.content.title, plan.title)
            XCTAssertEqual(req.content.body, plan.body)
            let next = (req.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            XCTAssertEqual(next, plan.fireDate)
        }
        rc.cancelAll()
        try await Task.sleep(nanoseconds: 300_000_000)
        let left = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Reminders.idPrefix) }
        XCTAssertTrue(left.isEmpty)
    }
}
