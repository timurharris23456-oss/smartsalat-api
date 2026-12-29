//
//  PrayerStore.swift
//  salattracker
//

import Foundation
import Combine
import CoreLocation

@MainActor
final class PrayerStore: ObservableObject {
    @Published private(set) var records: [String: DayRecord] = [:]
    @Published private(set) var todayTimes: [Prayer: Date] = [:]
    @Published private(set) var tomorrowFajr: Date?
    @Published private(set) var sunrise: Date?
    @Published private(set) var hasPreciseLocation = false
    @Published private(set) var selectedCity: City?

    private enum Keys {
        static let latitude = "savedLatitude"
        static let longitude = "savedLongitude"
    }

    private let service = PrayerTimeService()
    private let reminders: StreakReminderScheduler
    private let api = APIClient()
    private var coordinate: CLLocationCoordinate2D?
    private var computedForKey = ""

    /// The signed-in account this store is syncing for.
    private var session: (username: String, token: String)?

    // Sync state (see syncUp / pullAndMerge).
    private var isUploading = false
    private var uploadAgain = false
    private var pullsInFlight = 0
    private var pulledAt: Date?

    /// Times are displayed in the selected city's local time zone,
    /// or the device's when following GPS.
    var displayTimeZone: TimeZone {
        selectedCity?.timeZone ?? .current
    }

    /// The coordinate the app is currently using (selected city, GPS fix,
    /// or a time-zone estimate) — used for the Qibla direction.
    var currentCoordinate: CLLocationCoordinate2D { effectiveCoordinate }

    private static let dayKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// The saved place is loaded straight away: the first frame already shows
    /// today's times, and they must be the right ones.
    init(reminders: StreakReminderScheduler? = nil) {
        self.reminders = reminders ?? .shared
        loadSavedLocation()
        selectedCity = City.loadSelected()
    }

    func start() {
        loadSavedLocation()
        reloadPreferences()
    }

    // MARK: - Account session & sync

    /// Begin syncing for a signed-in account: show the local cache instantly,
    /// then pull the latest from the server.
    func startSession(username: String, token: String) {
        session = (username, token)
        pulledAt = nil
        loadRecords(for: username)
        recomputeTimes()
        Task { await syncDown() }
    }

    /// Clear the current account's data from memory on sign out.
    func endSession() {
        session = nil
        records = [:]
        reminders.remove()
    }

    /// Pull the account's records from the server and combine them with any marks
    /// it hasn't received yet (see RecordMerge), then upload those.
    func syncDown() async {
        await pullAndMerge()
        await syncUp()
    }

    private func pullAndMerge() async {
        guard let session else { return }
        pullsInFlight += 1
        defer { pullsInFlight -= 1 }
        let askedAt = Date()
        // Offline / server down — keep the local cache.
        guard let remote = try? await api.fetchRecords(token: session.token) else { return }
        // Signed out or switched account while waiting: not ours to apply.
        let username = session.username
        guard self.session?.username == username else { return }
        pulledAt = Date()

        let keepBothKey = SharedKeys.keepBothOnSync(for: username)
        let merged = RecordMerge.merge(
            // The shared copy, not `records`: the widget may have marked since.
            local: SharedStore.records(for: username),
            remote: remote.mapValues { day in
                DayRecord(
                    fard: Set(day.fard.compactMap(Prayer.init(rawValue:))),
                    sunnah: Set(day.sunnah.compactMap(Prayer.init(rawValue:))),
                    witr: day.witr
                )
            },
            // This answer may be from before a mark that a widget has sent since.
            unsynced: SharedStore.unsyncedDays(for: username)
                .union(SharedStore.daysSentByWidget(since: askedAt, for: username)),
            keepBoth: AppGroup.defaults.bool(forKey: keepBothKey))
        SharedStore.markUnsynced(merged.toUpload, for: username)
        records = merged.records
        saveRecords()
        AppGroup.defaults.removeObject(forKey: keepBothKey)
    }

    /// Upload the days the server hasn't confirmed. One upload runs at a time, so
    /// an older copy of a day can't land after a newer one; anything that fails
    /// stays marked and is retried on the next mark or when the app opens.
    func syncUp() async {
        guard !isUploading else { uploadAgain = true; return }
        isUploading = true
        defer { isUploading = false }
        repeat {
            uploadAgain = false
            guard let session else { return }
            let username = session.username
            let days = SharedStore.unsyncedDays(for: username)
            let sent = records.filter { days.contains($0.key) }
            guard !sent.isEmpty else { return }
            let payload = sent.mapValues { rec in
                APIClient.RemoteDay(
                    fard: rec.fard.map(\.rawValue),
                    sunnah: rec.sunnah.map(\.rawValue),
                    witr: rec.witr
                )
            }
            guard (try? await api.saveRecords(payload, token: session.token)) != nil else { continue }
            // A pull that started before this upload may still bring the old
            // version back, so leave the days marked until it has finished.
            guard pullsInFlight == 0 else { continue }
            let latest = SharedStore.records(for: username)
            SharedStore.markSynced(Set(sent.filter { latest[$0.key] == $0.value }.keys), for: username)
        } while uploadAgain
    }

    /// Re-reads the selected city and calculation settings (edited in
    /// SettingsView via UserDefaults) and recomputes times.
    func reloadPreferences() {
        selectedCity = City.loadSelected()
        recomputeTimes()
        WidgetReloader.reload()
    }

    /// Recomputes prayer times when the calendar day rolls over — here or, with a
    /// city in another time zone selected, there — or the time zone changes.
    func tick(now: Date) {
        if timesKey(for: now) != computedForKey {
            recomputeTimes(now: now)
        }
    }

    private func timesKey(for now: Date) -> String {
        let zone = displayTimeZone
        let cityDay = now.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day())
        return "\(Self.dayKey(for: now))|\(cityDay)|\(zone.identifier)|\(TimeZone.current.identifier)"
    }

    // MARK: - Daily records

    static func dayKey(for date: Date) -> String {
        dayKeyFormatter.string(from: date)
    }

    func record(for date: Date) -> DayRecord {
        records[Self.dayKey(for: date)] ?? DayRecord()
    }

    func toggleFard(_ prayer: Prayer, on date: Date = Date()) {
        var rec = record(for: date)
        if rec.fard.contains(prayer) {
            rec.fard.remove(prayer)
        } else {
            rec.fard.insert(prayer)
        }
        save(rec, on: date)
    }

    func toggleSunnah(_ prayer: Prayer, on date: Date = Date()) {
        var rec = record(for: date)
        if rec.sunnah.contains(prayer) {
            rec.sunnah.remove(prayer)
        } else {
            rec.sunnah.insert(prayer)
        }
        save(rec, on: date)
    }

    func toggleWitr(on date: Date = Date()) {
        var rec = record(for: date)
        rec.witr.toggle()
        save(rec, on: date)
    }

    // MARK: - History

    /// The earliest day the user has any record for (else today).
    var startDate: Date {
        let calendar = Calendar.current
        let recorded = records.keys.compactMap { Self.dayKeyFormatter.date(from: $0) }
        return recorded.min().map { calendar.startOfDay(for: $0) }
            ?? calendar.startOfDay(for: Date())
    }

    /// Consecutive days with at least one fard prayer completed. Today counts
    /// once its first prayer is marked; an untouched today doesn't break
    /// yesterday's run.
    var streak: Int { StreakMath.current(records: records) }

    // Records live in the shared App Group suite, cached per account, so the
    // widget can read them and its "tap to mark" intent can write them back.
    private func loadRecords(for username: String) {
        records = SharedStore.records(for: username)
    }

    private func saveRecords() {
        guard let session else { return }
        SharedStore.saveRecords(records, for: session.username)
        WidgetReloader.reload()
        refreshStreakReminder()
    }

    /// When the app comes forward: pick up prayers the widget marked meanwhile, and those
    /// from another phone with this account, and retry any upload that didn't get through.
    func adoptSharedRecords(now: Date = Date()) {
        guard let session else { return }
        let shared = SharedStore.records(for: session.username)
        if !shared.isEmpty, shared != records { records = shared }
        refreshStreakReminder()
        // Not again right after the app started, or each time someone looks away for a moment.
        let isFresh = pullsInFlight > 0 || pulledAt.map { abs(now.timeIntervalSince($0)) < 60 } ?? false
        Task { if isFresh { await syncUp() } else { await syncDown() } }
    }

    /// Save a day the user changed locally, then push it to the server.
    private func save(_ record: DayRecord, on date: Date) {
        let day = Self.dayKey(for: date)
        records[day] = record
        if let session { SharedStore.markUnsynced([day], for: session.username) }
        saveRecords()
        Task { await syncUp() }
    }

    // MARK: - Location & prayer times

    /// Saves a fresh fix from LocationManager and recomputes times.
    func updateLocation(_ coordinate: CLLocationCoordinate2D) {
        guard Self.isPlausible(coordinate) else { return }
        self.coordinate = coordinate
        hasPreciseLocation = true
        AppGroup.defaults.set(coordinate.latitude, forKey: Keys.latitude)
        AppGroup.defaults.set(coordinate.longitude, forKey: Keys.longitude)
        recomputeTimes()
        WidgetReloader.reload()
    }

    private func loadSavedLocation() {
        let defaults = AppGroup.defaults
        if let lat = defaults.object(forKey: Keys.latitude) as? Double,
           let lng = defaults.object(forKey: Keys.longitude) as? Double {
            let saved = CLLocationCoordinate2D(latitude: lat, longitude: lng)
            guard Self.isPlausible(saved) else { return }
            coordinate = saved
            hasPreciseLocation = true
        }
    }

    /// A coordinate far outside the device's time zone is almost certainly
    /// a simulator default (e.g. Apple Park while the Mac is set to New
    /// York) — ignore it rather than show times for the wrong region. On
    /// real devices the time zone follows the location, so real fixes pass.
    static func isPlausible(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let zoneMeridian = Double(TimeZone.current.secondsFromGMT()) / 3600 * 15
        var delta = abs(coordinate.longitude - zoneMeridian)
        if delta > 180 { delta = 360 - delta }
        return delta <= 45
    }

    private func recomputeTimes(now: Date = Date()) {
        let coordinate = effectiveCoordinate
        let timeZone = displayTimeZone
        let today = service.prayers(on: now, at: coordinate, timeZone: timeZone)
        todayTimes = Self.timesByPrayer(today)
        sunrise = today?.sunrise
        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) {
            tomorrowFajr = service.prayers(on: tomorrow, at: coordinate, timeZone: timeZone)?.fajr
        }
        computedForKey = timesKey(for: now)
        scheduleNotifications()
    }

    /// (Re)schedule prayer-time notifications for the current location/city, and
    /// the streak reminder, which waits for Isha.
    func scheduleNotifications() {
        NotificationScheduler.shared.rescheduleUpcoming(
            service: service,
            coordinate: effectiveCoordinate,
            timeZone: displayTimeZone
        )
        refreshStreakReminder()
    }

    /// Set tonight's or tomorrow's streak reminder, or cancel it. Uses the shared
    /// copy of the records: the widget may have marked since.
    func refreshStreakReminder() {
        guard let session else { return }
        reminders.refresh(records: SharedStore.records(for: session.username)) {
            [service, coordinate = effectiveCoordinate, timeZone = displayTimeZone] evening in
            service.prayers(on: evening, at: coordinate, timeZone: timeZone)?.isha
        }
    }

    /// The prayer whose time window is active right now, or nil when none is.
    /// Used to limit friend nudges to the current prayer. The window rule itself
    /// lives in `PrayerWindow.current` so it can be unit-tested with fixed times.
    func currentPrayer(at now: Date = Date()) -> Prayer? {
        guard let fajr = todayTimes[.fajr],
              let dhuhr = todayTimes[.dhuhr],
              let asr = todayTimes[.asr],
              let maghrib = todayTimes[.maghrib],
              let isha = todayTimes[.isha] else { return nil }
        return PrayerWindow.current(now: now, fajr: fajr, sunrise: sunrise,
                                    dhuhr: dhuhr, asr: asr, maghrib: maghrib, isha: isha)
    }

    private static func timesByPrayer(_ daily: DailyPrayers?) -> [Prayer: Date] {
        guard let daily else { return [:] }
        return [
            .fajr: daily.fajr,
            .dhuhr: daily.dhuhr,
            .asr: daily.asr,
            .maghrib: daily.maghrib,
            .isha: daily.isha,
        ]
    }

    /// The selected city wins; otherwise the GPS fix. Until either exists,
    /// place the user from their time zone: a known city in the same zone
    /// if we have one, else a rough estimate from the UTC offset.
    private var effectiveCoordinate: CLLocationCoordinate2D {
        if let selectedCity {
            return CLLocationCoordinate2D(latitude: selectedCity.latitude, longitude: selectedCity.longitude)
        }
        if let coordinate {
            return coordinate
        }
        if let zoneCity = City.all.first(where: { $0.timeZoneID == TimeZone.current.identifier }) {
            return CLLocationCoordinate2D(latitude: zoneCity.latitude, longitude: zoneCity.longitude)
        }
        let offsetHours = Double(TimeZone.current.secondsFromGMT()) / 3600
        return CLLocationCoordinate2D(latitude: 30, longitude: offsetHours * 15)
    }
}

#if DEBUG
extension PrayerStore {
    /// Sample-data store for the preview harness. It has no account, so nothing
    /// it changes is saved or sent.
    convenience init(sampleRecords: [String: DayRecord]) {
        self.init()
        records = sampleRecords
    }
}
#endif
