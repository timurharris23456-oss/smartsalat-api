//
//  WidgetData.swift
//  SalatWidgets
//
//  The snapshot a widget entry renders. Prayer times are computed inside the
//  widget (same code + saved location/settings as the app) so widgets work even
//  if the app hasn't been opened in days. Everything else is read from the
//  shared App Group store.
//

import Foundation
import CoreLocation

/// Resolves the coordinate/time zone the widget computes prayer times for,
/// mirroring PrayerStore: selected city → saved GPS fix → time-zone estimate.
enum WidgetLocation {
    static func coordinate() -> CLLocationCoordinate2D {
        if let city = City.loadSelected() {
            return CLLocationCoordinate2D(latitude: city.latitude, longitude: city.longitude)
        }
        if let lat = AppGroup.defaults.object(forKey: SharedKeys.latitude) as? Double,
           let lng = AppGroup.defaults.object(forKey: SharedKeys.longitude) as? Double {
            return CLLocationCoordinate2D(latitude: lat, longitude: lng)
        }
        if let zoneCity = City.all.first(where: { $0.timeZoneID == TimeZone.current.identifier }) {
            return CLLocationCoordinate2D(latitude: zoneCity.latitude, longitude: zoneCity.longitude)
        }
        let offsetHours = Double(TimeZone.current.secondsFromGMT()) / 3600
        return CLLocationCoordinate2D(latitude: 30, longitude: offsetHours * 15)
    }

    static func timeZone() -> TimeZone { City.loadSelected()?.timeZone ?? .current }
}

struct WidgetData {
    var todayTimes: [Prayer: Date]
    var tomorrowFajr: Date?
    var sunrise: Date?
    /// The clock of the chosen city, or of this phone.
    var timeZone: TimeZone = .current
    var marked: Set<Prayer>
    var streak: Int
    /// Whether there ever was a streak, also one that is over.
    var hadStreak: Bool
    var ayah: Ayah
    var leaderboard: [LeaderEntry]
    var isSignedIn: Bool

    /// Today's progress, 0...5.
    var markedCount: Int { marked.count }

    /// My streak with its rank, for the flame, the words and the bar.
    var mine: MyStreak { MyStreak(streak: streak, today: marked, hadStreak: hadStreak) }

    /// The sky the Salat Tracker shows at `now`.
    func sky(at now: Date) -> SkyPhase {
        SkyModel.state(now: now, times: todayTimes, sunrise: sunrise, tomorrowFajr: tomorrowFajr,
                       marked: marked).phase
    }

    /// "me" in the leaderboard snapshot, if signed in with friends data.
    var meID: String? { leaderboard.first(where: { $0.isYou })?.id }

    /// The next upcoming prayer relative to `now`.
    func nextPrayer(after now: Date) -> ScheduledPrayer? {
        WidgetSchedule.next(now: now, today: todayTimes, tomorrowFajr: tomorrowFajr)
    }

    /// Whether `prayer` can be marked at `now`: never before its time.
    func hasArrived(_ prayer: Prayer, at now: Date) -> Bool {
        todayTimes[prayer].map { $0 <= now } ?? true
    }

    // MARK: - Loading

    static func load(now: Date = Date()) -> WidgetData {
        let service = PrayerTimeService()
        let coord = WidgetLocation.coordinate()
        let tz = WidgetLocation.timeZone()
        let day = service.prayers(on: now, at: coord, timeZone: tz)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)
            .flatMap { service.prayers(on: $0, at: coord, timeZone: tz) }

        var times: [Prayer: Date] = [:]
        if let day {
            times = [.fajr: day.fajr, .dhuhr: day.dhuhr, .asr: day.asr,
                     .maghrib: day.maghrib, .isha: day.isha]
        }

        let records = SharedStore.records()
        let today = DayKey.string(for: now)
        let mine = MyStreak(records: records, now: now)
        let signedIn = SharedStore.username != nil

        // Friends as the app last saw them: on a new day nobody has prayed yet.
        var leaderboard = SharedStore.leaderboard().map { $0.seen(on: today) }
        // Keep "me" fresh in the leaderboard between friend refreshes.
        if let i = leaderboard.firstIndex(where: { $0.isYou }) {
            let me = leaderboard[i]
            leaderboard[i] = LeaderEntry(id: me.id, name: me.name, streak: mine.streak,
                                         completedCount: mine.today.count, isYou: true,
                                         avatarFile: me.avatarFile, prayed: mine.today, day: today,
                                         account: me.account, keepsPrayers: me.keepsPrayers)
        }

        return WidgetData(
            todayTimes: times,
            tomorrowFajr: tomorrow?.fajr,
            sunrise: day?.sunrise,
            timeZone: tz,
            marked: mine.today,
            streak: mine.streak,
            hadStreak: mine.hadStreak,
            ayah: AyahLibrary.ayah(on: now),
            leaderboard: leaderboard,
            isSignedIn: signedIn)
    }

    /// Sample data for the gallery / placeholder (no real account needed).
    static var placeholder: WidgetData {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        func at(_ h: Int, _ m: Int) -> Date {
            cal.date(bySettingHour: h, minute: m, second: 0, of: start) ?? start
        }
        let times: [Prayer: Date] = [.fajr: at(5, 58), .dhuhr: at(12, 8), .asr: at(14, 41),
                                      .maghrib: at(17, 2), .isha: at(18, 25)]
        let leaders = [
            LeaderEntry(id: "ahmed", name: "ahmed", streak: 64, completedCount: 3, isYou: false,
                        prayed: [.fajr, .dhuhr, .asr]),
            LeaderEntry(id: "you", name: "You", streak: 43, completedCount: 3, isYou: true,
                        prayed: [.fajr, .dhuhr, .asr]),
            LeaderEntry(id: "yusuf", name: "yusuf", streak: 39, completedCount: 2, isYou: false,
                        prayed: [.fajr, .dhuhr]),
        ]
        return WidgetData(
            todayTimes: times,
            tomorrowFajr: cal.date(byAdding: .day, value: 1, to: at(5, 58)),
            sunrise: at(7, 12),
            marked: [.fajr, .dhuhr, .asr],
            streak: 43,
            hadStreak: true,
            ayah: AyahLibrary.all.first { $0.reference == "Hud 11:114" } ?? AyahLibrary.all[0],
            leaderboard: leaders,
            isSignedIn: true)
    }
}
