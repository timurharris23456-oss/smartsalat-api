//
//  StreakReminder.swift
//  salattracker
//
//  One notification in the evening when a streak would end at midnight. It is set on
//  the phone, by the app and also by the widget, where prayers can be marked too.
//
//  Only one ever waits: for the first day that has no prayer yet. Today, or tomorrow
//  once today has one. After a missed day there is no streak, so nothing follows.
//

import Foundation
import UserNotifications

struct StreakReminder: Equatable {
    nonisolated static let id = "streak-reminder"

    /// The day whose midnight ends the streak ("2026-12-24").
    let day: String
    var time: Date
    let streak: Int

    var title: String {
        streak == 1 ? "Your streak ends tonight 🔥" : "Your \(streak.formatted(.number)) day streak ends tonight 🔥"
    }

    var body: String {
        let rank = StreakRank.earned(by: streak)
        return "Pray and mark it before midnight to keep \(rank.badge == nil ? "it" : "your \(rank.name) rank")."
    }

    /// The reminder for the streak that is alive now. Its time may have passed.
    /// `isha` answers with Isha on the evening it is given.
    static func next(records: [String: DayRecord], now: Date, isha: (Date) -> Date?) -> StreakReminder? {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: now)
        // Tomorrow can have a prayer already, after a flight to the west.
        while records[DayKey.string(for: day)]?.countsForStreak == true {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = next
        }
        let streak = StreakMath.current(records: records, now: day)
        guard streak > 0 else { return nil }
        return StreakReminder(day: DayKey.string(for: day), time: time(on: day, isha: isha), streak: streak)
    }

    /// 9:00 PM, or 15 minutes into Isha if that is later, but never after 11:15 PM.
    static func time(on day: Date, isha: (Date) -> Date?) -> Date {
        func at(_ hour: Int, _ minute: Int) -> Date {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        let evening = at(21, 0)
        guard let isha = isha(evening) else { return evening }
        return min(at(23, 15), max(evening, isha.addingTimeInterval(15 * 60)))
    }

    /// At this time on the phone's own clock, also if it is in another time zone by
    /// then: midnight moves along, too.
    var request: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let clock = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: time)
        return UNNotificationRequest(identifier: Self.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: clock, repeats: false))
    }
}

/// The phone's list of notifications. Tests use their own.
protocol NotificationList {
    func waitingIDs() async -> [String]
    func add(_ request: UNNotificationRequest) async throws
    func removeWaiting(_ ids: [String])
    /// The ones that came and are still on the lock screen.
    func removeShown(_ ids: [String])
}

extension UNUserNotificationCenter: NotificationList {
    nonisolated func waitingIDs() async -> [String] { await pendingNotificationRequests().map(\.identifier) }
    nonisolated func removeWaiting(_ ids: [String]) { removePendingNotificationRequests(withIdentifiers: ids) }
    nonisolated func removeShown(_ ids: [String]) { removeDeliveredNotifications(withIdentifiers: ids) }
}

/// Keeps the waiting reminder up to date.
@MainActor
final class StreakReminderScheduler {
    static let shared = StreakReminderScheduler()

    private let list: any NotificationList
    private let defaults: UserDefaults
    private var last: Task<Void, Never>?

    private enum Keys {
        /// When the waiting reminder comes, as a time and as the phone's clock showed it.
        static let time = "streakReminderTime"
        static let clock = "streakReminderClock"
        /// The last day a reminder came.
        static let shownDay = "streakReminderShownDay"
    }

    init(list: any NotificationList = UNUserNotificationCenter.current(), defaults: UserDefaults? = nil) {
        self.list = list
        self.defaults = defaults ?? AppGroup.defaults
        #if DEBUG
        if soon != nil { forget(); self.defaults.removeObject(forKey: Keys.shownDay) }
        #endif
    }

    /// Set, change or cancel the reminder so that it fits these records.
    @discardableResult
    func refresh(records: [String: DayRecord], now: Date = Date(),
                 isha: @escaping (Date) -> Date?) -> Task<Void, Never> {
        inTurn { await self.update(records: records, now: now, isha: isha) }
    }

    /// Nobody is logged in any more.
    @discardableResult
    func remove(now: Date = Date()) -> Task<Void, Never> {
        inTurn { await self.update(records: [:], now: now, isha: { _ in nil }) }
    }

    /// One after the other, so that the last change is the one that counts.
    private func inTurn(_ job: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = last
        let task = Task { @MainActor in
            await previous?.value
            await job()
        }
        last = task
        return task
    }

    private func update(records: [String: DayRecord], now: Date, isha: (Date) -> Date?) async {
        await noticeShown(now: now)
        let isOn = defaults.object(forKey: SharedKeys.streakReminder) as? Bool ?? true
        var next = isOn ? StreakReminder.next(records: records, now: now, isha: isha) : nil
        let endsTonight = next?.day == DayKey.string(for: now)
        // What came earlier this evening isn't true any more.
        if !endsTonight { list.removeShown([StreakReminder.id]) }
        #if DEBUG
        if let soon, endsTonight { next?.time = now.addingTimeInterval(soon) }
        #endif

        if let next, next.time > now, next.day != defaults.string(forKey: Keys.shownDay) {
            // Takes the place of the one that waits. Fails if notifications are off.
            if (try? await list.add(next.request)) != nil {
                defaults.set(next.time, forKey: Keys.time)
                defaults.set(Self.clock(next.time), forKey: Keys.clock)
            } else {
                forget()
            }
        } else {
            list.removeWaiting([StreakReminder.id])
            forget()
        }
    }

    /// Never two on one day, also if Isha or the time zone changes after the first. It
    /// has come if its time has passed and it doesn't wait any more.
    private func noticeShown(now: Date) async {
        guard let time = defaults.object(forKey: Keys.time) as? Date,
              let clock = defaults.string(forKey: Keys.clock),
              time <= now || clock <= Self.clock(now),
              await !list.waitingIDs().contains(StreakReminder.id) else { return }
        defaults.set(String(clock.prefix(10)), forKey: Keys.shownDay)
    }

    private func forget() {
        defaults.removeObject(forKey: Keys.time)
        defaults.removeObject(forKey: Keys.clock)
    }

    /// "2026-12-24 21:00:00", which can be compared as text.
    private static func clock(_ date: Date) -> String {
        let time = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return DayKey.string(for: date)
            + String(format: " %02d:%02d:%02d", time.hour ?? 0, time.minute ?? 0, time.second ?? 0)
    }

    #if DEBUG
    /// `-REMINDER_SOON 10` lets tonight's come 10 seconds after the last change, and once
    /// more after every launch.
    private var soon: TimeInterval? {
        let seconds = UserDefaults.standard.double(forKey: "REMINDER_SOON")
        return seconds > 0 ? seconds : nil
    }
    #endif
}
