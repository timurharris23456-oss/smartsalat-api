//
//  StreakReminderTests.swift
//  salattrackerTests
//
//  The evening's streak reminder: when it comes, what it says, that there is never
//  more than one, and that it follows every change, without touching the prayer times.
//

import CoreLocation
import UserNotifications
import XCTest
@testable import salattracker

@MainActor
final class StreakReminderTests: XCTestCase {
    private let suite = "StreakReminderTests"
    private var defaults: UserDefaults!
    private var list: FakeNotifications!

    /// December 24, 2026, a Thursday.
    private let noon = StreakTest.day(24)

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        list = FakeNotifications()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        NSTimeZone.default = NSTimeZone.system
    }

    private func scheduler() -> StreakReminderScheduler { StreakReminderScheduler(list: list, defaults: defaults) }

    private func run(_ count: Int, to day: Int) -> [String: DayRecord] {
        StreakTest.run(count, endingOn: StreakTest.day(day), prayers: 1)
    }

    /// Isha at this hour and minute on any evening.
    private func isha(_ hour: Int, _ minute: Int) -> (Date) -> Date? {
        { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
    }

    private func next(_ records: [String: DayRecord], _ now: Date? = nil) -> StreakReminder? {
        StreakReminder.next(records: records, now: now ?? noon, isha: isha(18, 25))
    }

    // MARK: Which day

    func testNotPrayedYetToday() {
        let reminder = next(run(43, to: 23))
        XCTAssertEqual(reminder?.day, "2026-12-24")
        XCTAssertEqual(reminder?.time, StreakTest.day(24, 21))
        XCTAssertEqual(reminder?.streak, 43)
    }

    func testPrayedToday() {
        let reminder = next(run(44, to: 24))
        XCTAssertEqual(reminder?.day, "2026-12-25", "not tonight, but tomorrow")
        XCTAssertEqual(reminder?.time, StreakTest.day(25, 21))
        XCTAssertEqual(reminder?.streak, 44, "with today in it")
    }

    func testNoStreakNoReminder() {
        XCTAssertNil(next([:]))
        XCTAssertNil(next(["2026-12-23": DayRecord(sunnah: [.fajr], witr: true)]), "only a fard prayer counts")
    }

    func testAfterAMissedDay() {
        XCTAssertNotNil(next(run(43, to: 23), StreakTest.day(24, 23, 59)))
        XCTAssertNil(next(run(43, to: 23), StreakTest.day(25, 0, 0)), "the 24th went by without a prayer")
        XCTAssertNil(next(run(43, to: 22)))
    }

    func testTomorrowIsMarkedAlreadyAfterAFlightToTheWest() {
        let reminder = next(run(5, to: 25))
        XCTAssertEqual(reminder?.day, "2026-12-26")
        XCTAssertEqual(reminder?.streak, 5)
    }

    // MARK: When

    func testTheTime() {
        func time(_ isha: Date?) -> Date { StreakReminder.time(on: StreakTest.day(24), isha: { _ in isha }) }
        XCTAssertEqual(time(StreakTest.day(24, 18, 25)), StreakTest.day(24, 21), "early Isha")
        XCTAssertEqual(time(StreakTest.day(24, 20, 45)), StreakTest.day(24, 21))
        XCTAssertEqual(time(StreakTest.day(24, 20, 46)), StreakTest.day(24, 21, 1))
        XCTAssertEqual(time(StreakTest.day(24, 22, 30)), StreakTest.day(24, 22, 45), "late Isha")
        XCTAssertEqual(time(StreakTest.day(24, 23, 0)), StreakTest.day(24, 23, 15))
        XCTAssertEqual(time(StreakTest.day(24, 23, 40)), StreakTest.day(24, 23, 15), "never later")
        XCTAssertEqual(time(StreakTest.day(25, 0, 50)), StreakTest.day(24, 23, 15), "Isha after midnight, in the far north")
        XCTAssertEqual(time(nil), StreakTest.day(24, 21), "no times for this place")
    }

    func testRealIshaTimes() {
        let service = PrayerTimeService()
        func clock(_ latitude: Double, _ longitude: Double, _ zone: String, _ month: Int) -> String {
            let zone = TimeZone(identifier: zone)!
            NSTimeZone.default = zone
            let day = Calendar.current.date(from: DateComponents(year: 2026, month: month, day: 21))!
            let time = StreakReminder.time(on: day) {
                service.prayers(on: $0, at: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), timeZone: zone)?.isha
            }
            let parts = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: time)
            XCTAssertEqual([parts.month, parts.day], [month, 21])
            return String(format: "%02d:%02d", parts.hour!, parts.minute!)
        }
        XCTAssertEqual(clock(38.79, -77.19, "America/New_York", 12), "21:00")
        let summer = clock(38.79, -77.19, "America/New_York", 6)
        XCTAssertTrue(("22:00"..."22:45").contains(summer), summer)
        XCTAssertEqual(clock(59.91, 10.75, "Europe/Oslo", 6), "23:15")
    }

    // MARK: What it says

    func testTheWords() {
        func words(_ streak: Int) -> [String] {
            let reminder = StreakReminder(day: "2026-12-24", time: noon, streak: streak)
            return [reminder.title, reminder.body]
        }
        XCTAssertEqual(words(1), ["Your streak ends tonight 🔥", "Pray and mark it before midnight to keep it."])
        XCTAssertEqual(words(2), ["Your 2 day streak ends tonight 🔥", "Pray and mark it before midnight to keep it."])
        XCTAssertEqual(words(3), ["Your 3 day streak ends tonight 🔥", "Pray and mark it before midnight to keep your Bronze rank."])
        XCTAssertEqual(words(43), ["Your 43 day streak ends tonight 🔥", "Pray and mark it before midnight to keep your Gold rank."])
        XCTAssertEqual(words(1_132)[0], "Your \(1_132.formatted(.number)) day streak ends tonight 🔥")
    }

    // MARK: Setting and cancelling it

    func testMarkingAndUnmarking() async {
        let scheduler = scheduler()
        await scheduler.refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        XCTAssertEqual(list.reminder?.content.title, "Your 43 day streak ends tonight 🔥")
        XCTAssertEqual(list.reminderClock, "2026-12-24 21:00")

        await scheduler.refresh(records: run(44, to: 24), now: noon, isha: isha(18, 25)).value
        XCTAssertEqual(list.reminder?.content.title, "Your 44 day streak ends tonight 🔥")
        XCTAssertEqual(list.reminderClock, "2026-12-25 21:00")

        await scheduler.refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        XCTAssertEqual(list.reminder?.content.title, "Your 43 day streak ends tonight 🔥")
        XCTAssertEqual(list.reminderClock, "2026-12-24 21:00", "tonight's is back")
        XCTAssertEqual(list.waiting.count, 1)
    }

    func testTheNextDayWithoutOpeningTheApp() async {
        await scheduler().refresh(records: run(43, to: 24), now: noon, isha: isha(18, 25)).value
        XCTAssertEqual(list.reminderClock, "2026-12-25 21:00")
        // The 25th goes by. Its reminder comes, and nothing else is waiting.
        list.time(passes: StreakTest.day(26))
        XCTAssertEqual(list.shown, [StreakReminder.id])
        XCTAssertTrue(list.waiting.isEmpty)
        // The app is opened on the 26th.
        await scheduler().refresh(records: run(43, to: 24), now: StreakTest.day(26), isha: isha(18, 25)).value
        XCTAssertTrue(list.waiting.isEmpty)
        XCTAssertTrue(list.shown.isEmpty, "what it says isn't true any more")
    }

    func testNeverTwoOnOneEvening() async {
        await scheduler().refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        list.time(passes: StreakTest.day(24, 21, 5))
        // Another city, with a later Isha.
        await scheduler().refresh(records: run(43, to: 23), now: StreakTest.day(24, 21, 5), isha: isha(22, 0)).value
        XCTAssertNil(list.reminder)
        XCTAssertEqual(list.shown, [StreakReminder.id], "still true, so it stays")
        // Marked after it came, unmarked, and marked again.
        await scheduler().refresh(records: run(44, to: 24), now: StreakTest.day(24, 21, 10), isha: isha(22, 0)).value
        XCTAssertEqual(list.reminderClock, "2026-12-25 22:15")
        XCTAssertTrue(list.shown.isEmpty)
        await scheduler().refresh(records: run(43, to: 23), now: StreakTest.day(24, 21, 11), isha: isha(22, 0)).value
        XCTAssertNil(list.reminder)
        await scheduler().refresh(records: run(44, to: 24), now: StreakTest.day(24, 21, 12), isha: isha(22, 0)).value
        XCTAssertEqual(list.reminderClock, "2026-12-25 22:15")
    }

    func testTooLateForTonight() async {
        await scheduler().refresh(records: run(43, to: 23), now: StreakTest.day(24, 21, 0), isha: isha(18, 25)).value
        XCTAssertTrue(list.waiting.isEmpty)
    }

    func testANewTimeZone() async {
        NSTimeZone.default = TimeZone(identifier: "America/New_York")!
        let records = run(43, to: 23)
        await scheduler().refresh(records: records, now: StreakTest.day(24), isha: isha(18, 25)).value
        let trigger = list.reminder?.trigger as? UNCalendarNotificationTrigger
        XCTAssertNil(trigger?.dateComponents.timeZone)
        XCTAssertEqual(list.reminderClock, "2026-12-24 21:00")

        // In Los Angeles, not opened on the way. 9 PM in New York has passed, but the
        // reminder still waits for 9 PM here.
        NSTimeZone.default = TimeZone(identifier: "America/Los_Angeles")!
        await scheduler().refresh(records: records, now: StreakTest.day(24, 18, 30), isha: isha(18, 15)).value
        XCTAssertEqual(list.reminderClock, "2026-12-24 21:00")
        XCTAssertEqual(list.waiting.count, 1)

        // In Riyadh it's the 25th already: the 24th went by without a prayer.
        NSTimeZone.default = TimeZone(identifier: "Asia/Riyadh")!
        await scheduler().refresh(records: records, now: StreakTest.day(25, 8), isha: isha(18, 40)).value
        XCTAssertTrue(list.waiting.isEmpty)
    }

    func testNotAgainAfterFlyingToTheWest() async {
        NSTimeZone.default = TimeZone(identifier: "America/New_York")!
        await scheduler().refresh(records: run(43, to: 23), now: StreakTest.day(24), isha: isha(18, 25)).value
        list.time(passes: StreakTest.day(24, 21, 30))
        let now = StreakTest.day(24, 21, 30)
        NSTimeZone.default = TimeZone(identifier: "America/Los_Angeles")!   // 6:30 PM on the same day
        await scheduler().refresh(records: run(43, to: 23), now: now, isha: isha(18, 15)).value
        XCTAssertNil(list.reminder)
    }

    func testTheSwitch() async {
        await scheduler().refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        XCTAssertNotNil(list.reminder, "on by default")
        defaults.set(false, forKey: SharedKeys.streakReminder)
        await scheduler().refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        XCTAssertNil(list.reminder)
        await scheduler().refresh(records: run(44, to: 24), now: noon, isha: isha(18, 25)).value
        XCTAssertNil(list.reminder)
        defaults.set(true, forKey: SharedKeys.streakReminder)
        await scheduler().refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        XCTAssertEqual(list.reminderClock, "2026-12-24 21:00")
    }

    func testNotificationsAreOffForTheApp() async {
        list.isAllowed = false
        await scheduler().refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        XCTAssertNil(list.reminder)
        // Turned on later the same day.
        list.isAllowed = true
        await scheduler().refresh(records: run(43, to: 23), now: StreakTest.day(24, 20), isha: isha(18, 25)).value
        XCTAssertEqual(list.reminderClock, "2026-12-24 21:00")
    }

    func testTheLastOfManyQuickChangesCounts() async {
        let scheduler = scheduler()
        for _ in 0..<10 {
            scheduler.refresh(records: run(44, to: 24), now: noon, isha: isha(18, 25))
            scheduler.refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25))
        }
        await scheduler.refresh(records: run(44, to: 24), now: noon, isha: isha(18, 25)).value
        XCTAssertEqual(list.reminderClock, "2026-12-25 21:00")
        XCTAssertEqual(list.waiting.count, 1)
    }

    // MARK: In the app

    func testTheAppKeepsItUpToDate() async throws {
        let user = "test-\(UUID().uuidString)", calendar = Calendar.current, now = Date()
        let today = calendar.startOfDay(for: now), yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        FakeServer.shared.reset()
        URLProtocol.registerClass(FakeServer.Handler.self)
        defer {
            URLProtocol.unregisterClass(FakeServer.Handler.self)
            for key in [SharedKeys.records(for: user), SharedKeys.unsyncedDays(for: user), SharedKeys.keepBothOnSync(for: user)] {
                AppGroup.defaults.removeObject(forKey: key)
            }
        }
        func waits(for day: Date?, _ title: String, _ what: String) async {
            let right = day.map { DayKey.string(for: $0) + " " + title }
            func now() -> String? { list.reminder.map { "\(list.reminderClock!.prefix(10)) \($0.content.title)" } }
            for _ in 0..<150 where now() != right { try? await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(now(), right, what)
        }
        let one = "Your streak ends tonight 🔥", two = "Your 2 day streak ends tonight 🔥"

        let store = PrayerStore(reminders: scheduler())
        store.startSession(username: user, token: FakeServer.tokenPrefix + user)
        await waits(for: nil, "", "no streak")
        store.toggleFard(.fajr, on: now)                                 // the prayer page and SalatStreaks
        await waits(for: tomorrow, one, "marked today")
        store.toggleFard(.dhuhr, on: yesterday)                          // History
        await waits(for: tomorrow, two, "yesterday marked in History")

        // The widget, while the app is closed: like `WidgetMarking.toggle`, it flags the
        // day and keeps it, without the prayer. Then a late download can't bring it back.
        let evening = calendar.date(bySettingHour: 20, minute: 59, second: 0, of: now)!
        var shared = SharedStore.records(for: user)
        shared[DayKey.string(for: today)]?.fard.remove(.fajr)
        SharedStore.markUnsynced([DayKey.string(for: today)], for: user)
        SharedStore.saveRecords(shared, for: user)
        store.adoptSharedRecords()
        if now < evening {
            await waits(for: today, one, "unmarked in the widget")
        } else {
            await waits(for: nil, "", "unmarked in the widget, after tonight's time")
        }

        // Another phone marked today.
        try? await Task.sleep(for: .milliseconds(300))                   // uploads are done
        FakeServer.shared.set([DayKey.string(for: today): ["asr"], DayKey.string(for: yesterday): ["dhuhr"]], for: user)
        SharedStore.markSynced([DayKey.string(for: today), DayKey.string(for: yesterday)], for: user)
        await store.syncDown()
        await waits(for: tomorrow, two, "from the server")

        store.endSession()
        await waits(for: nil, "", "logged out")
        store.scheduleNotifications()
        store.refreshStreakReminder()
        await waits(for: nil, "", "stays away")
    }

    // MARK: Beside the prayer times

    func testThePrayerTimesLeaveTheReminderAlone() async {
        let prayers = NotificationScheduler(list: list), service = PrayerTimeService()
        let springfield = CLLocationCoordinate2D(latitude: 38.79, longitude: -77.19)
        await scheduler().refresh(records: run(43, to: 23), now: noon, isha: isha(18, 25)).value
        list.waiting["Fajr-2020-1-1"] = UNNotificationRequest(identifier: "Fajr-2020-1-1", content: UNNotificationContent(), trigger: nil)

        await prayers.rescheduleUpcoming(service: service, coordinate: springfield).value
        let first = list.waiting
        XCTAssertNotNil(list.reminder)
        XCTAssertNil(first["Fajr-2020-1-1"], "an old one goes")
        XCTAssertTrue((31...36).contains(first.count), "seven days of five prayers, less today's that passed, and the reminder")
        XCTAssertLessThan(first.count, 64)

        await prayers.rescheduleUpcoming(service: service, coordinate: springfield).value
        XCTAssertEqual(Set(list.waiting.keys), Set(first.keys))
        await scheduler().remove(now: noon).value
        XCTAssertEqual(list.waiting.count, first.count - 1, "logging out takes only the reminder away")
    }

    func testThePrayerTimesSayWhatTheyAlwaysSaid() throws {
        let zone = TimeZone(identifier: "America/New_York")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 1))!
        let requests = NotificationScheduler.requests(service: PrayerTimeService(), coordinate: .init(latitude: 38.79, longitude: -77.19),
                                                      timeZone: zone, days: 7, now: morning)
        XCTAssertEqual(requests.count, 35)
        XCTAssertEqual(requests.prefix(5).map(\.identifier),
                       ["Fajr-2026-12-24", "Dhuhr-2026-12-24", "Asr-2026-12-24", "Maghrib-2026-12-24", "Isha-2026-12-24"])
        XCTAssertEqual(requests[1].content.title, "Dhuhr")
        XCTAssertEqual(requests[6].content.title, "Jumu'ah / Dhuhr", "Friday")
        XCTAssertEqual(requests[0].content.body, "Fajr has arrived! Complete it and Allah will reward you!")
        XCTAssertEqual((requests[0].trigger as? UNCalendarNotificationTrigger)?.dateComponents.timeZone, zone)
    }
}

/// The phone's list of notifications, for tests.
@MainActor
private final class FakeNotifications: NotificationList {
    var waiting: [String: UNNotificationRequest] = [:]
    var shown: Set<String> = []
    var isAllowed = true

    var reminder: UNNotificationRequest? { waiting[StreakReminder.id] }

    /// "2026-12-24 21:00"
    var reminderClock: String? {
        guard let clock = (reminder?.trigger as? UNCalendarNotificationTrigger)?.dateComponents else { return nil }
        return String(format: "%04d-%02d-%02d %02d:%02d", clock.year!, clock.month!, clock.day!, clock.hour!, clock.minute!)
    }

    func time(passes now: Date) {
        for (id, request) in waiting {
            guard let clock = (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents,
                  let time = Calendar.current.date(from: clock), time <= now else { continue }
            waiting[id] = nil
            shown.insert(id)
        }
    }

    func waitingIDs() async -> [String] {
        await Task.yield()
        return Array(waiting.keys)
    }

    func add(_ request: UNNotificationRequest) async throws {
        await Task.yield()
        guard isAllowed else { throw UNError(.notificationsNotAllowed) }
        waiting[request.identifier] = request
    }

    func removeWaiting(_ ids: [String]) { for id in ids { waiting[id] = nil } }
    func removeShown(_ ids: [String]) { shown.subtract(ids) }
}
