//
//  PrayerWindow.swift
//  salattracker
//
//  Pure, UI-free logic for "which prayer's time window is active now". Kept
//  separate from PrayerStore so it can be unit-tested with fixed times.
//

import Foundation

enum PrayerWindow {
    /// The prayer whose time window contains `now`, or nil when none does.
    /// Fajr runs until sunrise; the gap between sunrise and Dhuhr has no current
    /// prayer; Dhuhr/Asr/Maghrib each run until the next prayer; Isha runs until
    /// the day rolls over (the caller recomputes times at the day boundary).
    /// When `sunrise` is nil the Fajr window is treated as running until Dhuhr.
    static func current(now: Date,
                        fajr: Date, sunrise: Date?,
                        dhuhr: Date, asr: Date, maghrib: Date, isha: Date) -> Prayer? {
        if now < fajr { return nil }
        if now < dhuhr {
            // Fajr's window ends at sunrise; the gap until Dhuhr has no current prayer.
            if let sunrise { return now < sunrise ? .fajr : nil }
            return .fajr
        }
        if now < asr { return .dhuhr }
        if now < maghrib { return .asr }
        if now < isha { return .maghrib }
        return .isha
    }
}
