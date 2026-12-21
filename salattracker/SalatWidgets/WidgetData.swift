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
    var marked: Set<Prayer>
    var streak: Int
    var displayName: String
    var ayah: Ayah
    var leaderboard: [LeaderEntry]
    var isSignedIn: Bool

    /// Today's progress, 0...5.
    var markedCount: Int { marked.count }

    /// "me" in the leaderboard snapshot, if signed in with friends data.
    var meID: String? { leaderboard.first(where: { $0.isYou })?.id }

    /// The next upcoming prayer relative to `now`.
    func nextPrayer(after now: Date) -> ScheduledPrayer? {
        WidgetSchedule.next(now: now, today: todayTimes, tomorrowFajr: tomorrowFajr)
    }

    /// The prayer whose window is active right now (for the "current" highlight).
    func currentPrayer(at now: Date) -> Prayer? {
        guard let fajr = todayTimes[.fajr], let dhuhr = todayTimes[.dhuhr],
              let asr = todayTimes[.asr], let maghrib = todayTimes[.maghrib],
              let isha = todayTimes[.isha] else { return nil }
        return PrayerWindow.current(now: now, fajr: fajr, sunrise: sunrise,
                                    dhuhr: dhuhr, asr: asr, maghrib: maghrib, isha: isha)
    }

    // MARK: - Loading

    static func load(now: Date = Date()) -> WidgetData {
        let service = PrayerTimeService()
        let coord = WidgetLocation.coordinate()
        let tz = WidgetLocation.timeZone()
        let today = service.prayers(on: now, at: coord, timeZone: tz)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)
            .flatMap { service.prayers(on: $0, at: coord, timeZone: tz) }

        var times: [Prayer: Date] = [:]
        if let today {
            times = [.fajr: today.fajr, .dhuhr: today.dhuhr, .asr: today.asr,
                     .maghrib: today.maghrib, .isha: today.isha]
        }

        let records = SharedStore.records()
        let marked = records[DayKey.string(for: now)]?.fard ?? []
        let streak = StreakMath.current(records: records, now: now)
        let signedIn = SharedStore.username != nil

        // Keep "me" fresh in the leaderboard between friend refreshes.
        var leaderboard = SharedStore.leaderboard()
        if let i = leaderboard.firstIndex(where: { $0.isYou }) {
            let me = leaderboard[i]
            leaderboard[i] = LeaderEntry(id: me.id, name: me.name, streak: streak,
                                         completedCount: marked.count, isYou: true,
                                         avatarFile: me.avatarFile)
        }

        return WidgetData(
            todayTimes: times,
            tomorrowFajr: tomorrow?.fajr,
            sunrise: today?.sunrise,
            marked: marked,
            streak: streak,
            displayName: SharedStore.displayName?.isEmpty == false ? SharedStore.displayName! : "You",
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
            LeaderEntry(id: "ahmed", name: "ahmed", streak: 44, completedCount: 5, isYou: false),
            LeaderEntry(id: "you", name: "You", streak: 43, completedCount: 3, isYou: true),
            LeaderEntry(id: "yusuf", name: "yusuf", streak: 21, completedCount: 2, isYou: false),
        ]
        return WidgetData(
            todayTimes: times,
            tomorrowFajr: cal.date(byAdding: .day, value: 1, to: at(5, 58)),
            sunrise: at(7, 12),
            marked: [.fajr, .dhuhr, .asr],
            streak: 43,
            displayName: "You",
            ayah: AyahLibrary.all.first { $0.reference == "Hud 11:114" } ?? AyahLibrary.all[0],
            leaderboard: leaders,
            isSignedIn: true)
    }
}
