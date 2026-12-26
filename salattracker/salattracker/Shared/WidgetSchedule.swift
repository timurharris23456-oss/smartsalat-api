//
//  WidgetSchedule.swift
//  salattracker
//
//  Pure "which prayer is next" logic for the widget timelines, kept UI-free so
//  it can be unit-tested with fixed times.
//

import Foundation

struct ScheduledPrayer: Equatable {
    let prayer: Prayer
    let time: Date
    /// Tomorrow's Fajr, once all of today's prayer times have passed.
    var isTomorrow = false
}

enum WidgetSchedule {
    private static let order: [Prayer] = [.fajr, .dhuhr, .asr, .maghrib, .isha]

    /// The next upcoming fard prayer strictly after `now`. Scans today's five
    /// times in order; once all have passed (after Isha) returns tomorrow's Fajr.
    static func next(now: Date, today: [Prayer: Date], tomorrowFajr: Date?) -> ScheduledPrayer? {
        for prayer in order {
            if let time = today[prayer], time > now {
                return ScheduledPrayer(prayer: prayer, time: time)
            }
        }
        if let fajr = tomorrowFajr {
            return ScheduledPrayer(prayer: .fajr, time: fajr, isTomorrow: true)
        }
        return nil
    }

    /// From this long before a prayer its countdown is short: "59 min" instead of "1 hr".
    static let shortCountdown: TimeInterval = 59 * 60

    /// "10 hr, 25 min" or "18 min". Rounded up, so it never says 0 while there is time left.
    static let countdownStyle = Duration.UnitsFormatStyle(
        allowedUnits: [.hours, .minutes], width: .abbreviated,
        fractionalPart: .hide(rounded: .awayFromZero))

    /// How much room a countdown needs from `now` until the widget's next change (`refreshDates`):
    /// "1 hr, 6 min" still becomes "1 hr" and "59 min", "48 min" becomes "10 min".
    static func widestCountdown(from now: Date, to time: Date) -> Duration {
        let minutes = Int((time.timeIntervalSince(now) / 60).rounded(.up))
        if minutes >= 60 { return .seconds((minutes / 60 * 60 + 59) * 60) }
        return .seconds((minutes >= 10 ? 59 : 9) * 60)
    }

    struct Day {
        let times: [Prayer: Date]
        let sunrise: Date?
    }

    /// Everything that changes what a widget shows from `now` onward: the prayer times,
    /// sunrise (Fajr's sky ends there), midnight (a new day starts with nothing marked) and
    /// the moments a countdown gets short. With tomorrow as the second day the widgets stay
    /// right even when iOS lets them wait for their next update.
    static func refreshDates(now: Date, days: [Day], midnight: Date?) -> [Date] {
        let prayers = days.flatMap(\.times.values)
        let dates = prayers + prayers.map { $0.addingTimeInterval(-shortCountdown) }
            + prayers.map { $0.addingTimeInterval(-9 * 60) }    // one digit less, so a smaller pill
            + days.compactMap(\.sunrise) + [midnight].compactMap { $0 }
        return Set(dates.filter { $0 > now }).sorted()
    }
}
