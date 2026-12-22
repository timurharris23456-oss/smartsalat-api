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
            return ScheduledPrayer(prayer: .fajr, time: fajr)
        }
        return nil
    }

    /// Timeline refresh points from `now` onward — each remaining prayer time
    /// today, midnight (a new day starts with nothing marked) and tomorrow's
    /// Fajr — so "next prayer" and the checks flip exactly on time.
    static func refreshDates(now: Date, today: [Prayer: Date], tomorrowFajr: Date?,
                             midnight: Date? = nil) -> [Date] {
        var dates = order.compactMap { today[$0] }
        if let midnight { dates.append(midnight) }
        if let tomorrowFajr { dates.append(tomorrowFajr) }
        return dates.filter { $0 > now }.sorted()
    }
}
