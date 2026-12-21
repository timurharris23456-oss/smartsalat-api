//
//  SkyState.swift
//  salattracker
//
//  Pure, UI-free logic that decides which "sky" and hero to show at the top of
//  the Salat Tracker tab. Kept separate from the views so it can be unit-tested
//  with fixed times (see SkyStateTests). No SwiftUI imports here on purpose.
//

import Foundation

/// Which sky background to paint. Each prayer maps to a time-of-day look;
/// `allDone` reuses the night look with the "all 5 prayed" message.
enum SkyPhase: String, Equatable, CaseIterable {
    case fajr      // dawn — dark blue → pink, stars fading
    case dhuhr     // bright blue noon, sun, soft clouds
    case asr       // golden afternoon, lower sun
    case maghrib   // sunset — purple → orange, sun at the horizon
    case isha      // night — stars + crescent moon
    case allDone   // night sky with "All 5 prayed 🔥"

    /// The look a featured prayer paints the sky with.
    static func of(_ prayer: Prayer) -> SkyPhase {
        switch prayer {
        case .fajr: .fajr
        case .dhuhr: .dhuhr
        case .asr: .asr
        case .maghrib: .maghrib
        case .isha: .isha
        }
    }
}

/// How the hero reads: the upcoming prayer, the current (started, unmarked)
/// prayer, or the celebratory all-done state.
enum SkyHeroMode: Equatable {
    case next       // "NEXT PRAYER" + "in Xm"
    case current    // "TIME FOR" + "ends in Xm"
    case allDone    // "All 5 prayed 🔥" + "Fajr tomorrow · <time>"
}

/// Everything the sky header needs to render, derived purely from the clock,
/// the day's prayer times, and which fard prayers are already marked.
struct SkyState: Equatable {
    let phase: SkyPhase
    let mode: SkyHeroMode
    /// The featured prayer (nil only for `allDone`).
    let prayer: Prayer?
    /// The featured prayer's time, shown in the time pill (tomorrow's Fajr for
    /// `allDone`).
    let prayerTime: Date?
    /// The moment the live countdown counts down to.
    let countdownTo: Date?
    /// Tomorrow's Fajr, for the `allDone` subtitle.
    let tomorrowFajr: Date?
}

enum SkyModel {
    private static let order: [Prayer] = [.fajr, .dhuhr, .asr, .maghrib, .isha]

    /// Decide the sky + hero for `now`.
    ///
    /// Priority: all five marked → celebrate; else a started-but-unmarked prayer
    /// → "TIME FOR" it; else the next upcoming prayer (tomorrow's Fajr once the
    /// day's prayers have all passed).
    static func state(now: Date,
                      times: [Prayer: Date],
                      sunrise: Date?,
                      tomorrowFajr: Date?,
                      marked: Set<Prayer>) -> SkyState {
        // Times not computed yet — show a neutral "next: Fajr" placeholder.
        guard let fajr = times[.fajr], let dhuhr = times[.dhuhr],
              let asr = times[.asr], let maghrib = times[.maghrib],
              let isha = times[.isha] else {
            return SkyState(phase: .fajr, mode: .next, prayer: .fajr,
                            prayerTime: times[.fajr], countdownTo: times[.fajr],
                            tomorrowFajr: tomorrowFajr)
        }

        // 1. The whole day is done — celebrate, point at tomorrow's Fajr.
        if marked.count >= order.count {
            return SkyState(phase: .allDone, mode: .allDone, prayer: nil,
                            prayerTime: tomorrowFajr, countdownTo: tomorrowFajr,
                            tomorrowFajr: tomorrowFajr)
        }

        // 2. A prayer's window is open and it isn't marked yet — "TIME FOR".
        if let current = PrayerWindow.current(now: now, fajr: fajr, sunrise: sunrise,
                                              dhuhr: dhuhr, asr: asr,
                                              maghrib: maghrib, isha: isha),
           !marked.contains(current) {
            return SkyState(phase: .of(current), mode: .current, prayer: current,
                            prayerTime: times[current],
                            countdownTo: windowEnd(of: current, times: times,
                                                   sunrise: sunrise,
                                                   tomorrowFajr: tomorrowFajr),
                            tomorrowFajr: tomorrowFajr)
        }

        // 3. The next upcoming prayer today.
        for prayer in order {
            if let time = times[prayer], time > now {
                return SkyState(phase: .of(prayer), mode: .next, prayer: prayer,
                                prayerTime: time, countdownTo: time,
                                tomorrowFajr: tomorrowFajr)
            }
        }

        // 4. Everything today has passed (and the day isn't complete) — look
        //    ahead to tomorrow's Fajr under a dawn sky.
        return SkyState(phase: .fajr, mode: .next, prayer: .fajr,
                        prayerTime: tomorrowFajr, countdownTo: tomorrowFajr,
                        tomorrowFajr: tomorrowFajr)
    }

    /// When a prayer's window ends — used for the "ends in Xm" countdown.
    /// Mirrors PrayerWindow's boundaries (Fajr → sunrise, each prayer → the next,
    /// Isha → tomorrow's Fajr).
    static func windowEnd(of prayer: Prayer,
                          times: [Prayer: Date],
                          sunrise: Date?,
                          tomorrowFajr: Date?) -> Date? {
        switch prayer {
        case .fajr: sunrise ?? times[.dhuhr]
        case .dhuhr: times[.asr]
        case .asr: times[.maghrib]
        case .maghrib: times[.isha]
        case .isha: tomorrowFajr
        }
    }
}
