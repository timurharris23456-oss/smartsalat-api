//
//  CurrentPrayerTests.swift
//  salattrackerTests
//
//  Unit tests for the current-prayer time-window logic (PrayerWindow.current),
//  which PrayerStore.currentPrayer(at:) forwards to.
//

import XCTest
@testable import salattracker

@MainActor
final class CurrentPrayerTests: XCTestCase {

    // A fixed day in UTC so Date ordering is deterministic. Only relative
    // ordering matters to the logic under test.
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func t(_ hour: Int, _ minute: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 6, day: 15,
                                      hour: hour, minute: minute))!
    }

    // Times from the task: Fajr 6:09, sunrise 7:20, Dhuhr 12:08,
    // Asr 14:41, Maghrib 17:02, Isha 18:25.
    private var fajr: Date { t(6, 9) }
    private var sunrise: Date { t(7, 20) }
    private var dhuhr: Date { t(12, 8) }
    private var asr: Date { t(14, 41) }
    private var maghrib: Date { t(17, 2) }
    private var isha: Date { t(18, 25) }

    private func current(at now: Date, sunrise: Date? = nil) -> Prayer? {
        PrayerWindow.current(now: now, fajr: fajr, sunrise: sunrise ?? self.sunrise,
                             dhuhr: dhuhr, asr: asr, maghrib: maghrib, isha: isha)
    }

    // MARK: - The eight cases from the task

    func testBeforeFajrIsNil()            { XCTAssertNil(current(at: t(5, 0))) }
    func testMorningIsFajr()              { XCTAssertEqual(current(at: t(6, 30)), .fajr) }
    func testAfterSunriseBeforeDhuhrNil() { XCTAssertNil(current(at: t(9, 0))) }
    func testEarlyAfternoonIsDhuhr()      { XCTAssertEqual(current(at: t(13, 0)), .dhuhr) }
    func testMidAfternoonIsAsr()          { XCTAssertEqual(current(at: t(15, 0)), .asr) }
    func testEveningIsMaghrib()           { XCTAssertEqual(current(at: t(17, 30)), .maghrib) }
    func testNightIsIsha()                { XCTAssertEqual(current(at: t(21, 0)), .isha) }
    func testLateNightIsIsha()            { XCTAssertEqual(current(at: t(23, 59)), .isha) }

    // MARK: - Window boundaries (inclusive start, exclusive end)

    func testExactFajrIsFajr()     { XCTAssertEqual(current(at: fajr), .fajr) }
    func testExactSunriseIsNil()   { XCTAssertNil(current(at: sunrise)) }      // Fajr window has ended
    func testExactDhuhrIsDhuhr()   { XCTAssertEqual(current(at: dhuhr), .dhuhr) }
    func testExactAsrIsAsr()       { XCTAssertEqual(current(at: asr), .asr) }
    func testExactMaghribMaghrib() { XCTAssertEqual(current(at: maghrib), .maghrib) }
    func testExactIshaIsIsha()     { XCTAssertEqual(current(at: isha), .isha) }

    // Missing sunrise: the whole pre-Dhuhr span falls back to Fajr.
    func testNoSunriseArgTreatsPreDhuhrAsFajr() {
        let p = PrayerWindow.current(now: t(9, 0), fajr: fajr, sunrise: nil,
                                     dhuhr: dhuhr, asr: asr, maghrib: maghrib, isha: isha)
        XCTAssertEqual(p, .fajr)
    }
}
