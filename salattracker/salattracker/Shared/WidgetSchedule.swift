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
    /// today plus tomorrow's Fajr — so "next prayer" flips exactly on time.
    static func refreshDates(now: Date, today: [Prayer: Date], tomorrowFajr: Date?) -> [Date] {
        var dates = order.compactMap { today[$0] }.filter { $0 > now }
        if let fajr = tomorrowFajr, fajr > now { dates.append(fajr) }
        return dates.sorted()
    }
}
