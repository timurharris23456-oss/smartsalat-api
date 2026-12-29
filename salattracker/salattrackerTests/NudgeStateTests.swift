//
//  NudgeStateTests.swift
//  salattrackerTests
//
//  Unit tests for the leaderboard nudge-button rule (StreakEntry.nudgeState),
//  which decides whether a row shows a Nudge button, a "Nudged" pill, or nothing.
//

import XCTest
@testable import salattracker

@MainActor
final class NudgeStateTests: XCTestCase {

    private func friend(completed: Set<Prayer> = [],
                        nudged: Set<Prayer> = [],
                        privacy: FriendPrivacy = .full,
                        isYou: Bool = false) -> StreakEntry {
        StreakEntry(id: "f1", name: "Friend", streak: 3,
                    completedToday: completed, isYou: isYou,
                    nudgedToday: nudged, privacy: privacy)
    }

    /// The current prayer at 9 PM, using the same window logic the app uses.
    private let nightCurrentPrayer: Prayer? = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        func t(_ h: Int, _ m: Int) -> Date {
            c.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: h, minute: m))!
        }
        return PrayerWindow.current(now: t(21, 0), fajr: t(6, 9), sunrise: t(7, 20),
                                    dhuhr: t(12, 8), asr: t(14, 41),
                                    maghrib: t(17, 2), isha: t(18, 25))
    }()

    // Scenario from the task: a friend who missed all 5 prayers, at 9 PM.
    func testAtNightCurrentPrayerIsIsha() {
        XCTAssertEqual(nightCurrentPrayer, .isha)
    }

    func testMissedAllAtNightOnlyIshaIsNudgeable() {
        let f = friend(completed: [])              // missed every prayer
        // Only the current prayer (Isha) can be nudged.
        XCTAssertEqual(f.nudgeState(current: nightCurrentPrayer), .nudge(.isha))
        // Prayers whose windows have passed are never offered — the row only ever
        // exposes the current prayer, so there is no Fajr/Dhuhr/Asr/Maghrib button.
    }

    func testAfterNudgingIshaShowsNudged() {
        let f = friend(completed: [], nudged: [.isha])
        XCTAssertEqual(f.nudgeState(current: .isha), .nudged)
    }

    /// The server knows the friend's clock: none at night there, and none for what is over.
    func testOnlyWhatTheServerAllows() {
        var f = friend()
        f.canNudge = [.isha]
        XCTAssertEqual(f.nudgeState(current: .isha), .nudge(.isha))
        f.canNudge = []
        XCTAssertEqual(f.nudgeState(current: .isha), .hidden)
        f.nudgedToday = [.isha]
        XCTAssertEqual(f.nudgeState(current: .isha), .nudged, "what I sent still shows")
        f.nudgedToday = []
        f.canNudge = nil
        XCTAssertEqual(f.nudgeState(current: .isha), .nudge(.isha), "an older server doesn't say")
    }

    func testFriendAlreadyPrayedIshaHidesControl() {
        let f = friend(completed: [.isha])
        XCTAssertEqual(f.nudgeState(current: .isha), .hidden)
    }

    func testNoCurrentPrayerHidesControl() {
        let f = friend(completed: [])
        XCTAssertEqual(f.nudgeState(current: nil), .hidden)
    }

    func testStreakOnlyFriendHidesControl() {
        let f = friend(completed: [], privacy: .streakOnly)
        XCTAssertEqual(f.nudgeState(current: .isha), .hidden)
    }

    func testOwnRowHidesControl() {
        let me = friend(completed: [], isYou: true)
        XCTAssertEqual(me.nudgeState(current: .isha), .hidden)
    }

    // A fresh nudge is offered once per prayer; nudging one prayer doesn't gate
    // the next window (verified by changing the current prayer).
    func testDifferentWindowNudgeableAfterPreviousNudged() {
        let f = friend(completed: [], nudged: [.maghrib])  // nudged earlier window
        XCTAssertEqual(f.nudgeState(current: .isha), .nudge(.isha))
    }
}
