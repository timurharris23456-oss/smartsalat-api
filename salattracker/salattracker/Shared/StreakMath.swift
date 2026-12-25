//
//  StreakMath.swift
//  salattracker
//
//  Pure day-key and streak math shared by PrayerStore and the widget, so the
//  streak the widget shows matches the app exactly.
//

import Foundation

/// Formats a date to the "yyyy-MM-dd" key that records are stored under.
enum DayKey {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(for date: Date) -> String { formatter.string(from: date) }
    static func date(of day: String) -> Date? { formatter.date(from: day) }
}

enum StreakMath {
    /// Consecutive days with at least one fard prayer. Today counts once its
    /// first prayer is marked; an untouched today doesn't break yesterday's run.
    static func current(records: [String: DayRecord],
                        now: Date = Date(),
                        calendar: Calendar = .current) -> Int {
        func rec(_ date: Date) -> DayRecord { records[DayKey.string(for: date)] ?? DayRecord() }
        var day = calendar.startOfDay(for: now)
        if !rec(day).countsForStreak {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while rec(day).countsForStreak {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}
