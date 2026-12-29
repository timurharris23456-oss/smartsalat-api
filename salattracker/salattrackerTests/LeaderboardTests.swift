//
//  LeaderboardTests.swift
//  salattrackerTests
//
//  Unit tests for the SalatStreaks leaderboard ordering (Leaderboard.placed):
//  streak desc, tie-breaks (prayers today, then account), "You" ranked in line,
//  and hidden-streak (streak-only) friends placed last with no rank.
//

import XCTest
@testable import salattracker

@MainActor
final class LeaderboardTests: XCTestCase {

    /// Build an entry. `done` = how many prayers are marked today (drives the
    /// prayers-today tie-break and completedCount).
    private func entry(_ name: String, streak: Int, done: Int = 0,
                       isYou: Bool = false, privacy: FriendPrivacy = .full,
                       id: String? = nil) -> StreakEntry {
        StreakEntry(id: id ?? name.lowercased(), name: name, streak: streak,
                    completedToday: Set(Prayer.allCases.prefix(done)),
                    isYou: isYou, nudgedToday: [], privacy: privacy)
    }

    func testNormalOrderByStreakDescending() {
        let rows = Leaderboard.placed([entry("A", streak: 3),
                                       entry("B", streak: 7),
                                       entry("C", streak: 5)])
        XCTAssertEqual(rows.map(\.entry.name), ["B", "C", "A"])
        XCTAssertEqual(rows.map(\.place), [1, 2, 3])
    }

    func testTieBrokenByPrayersMarkedToday() {
        // Same streak → the one with more prayers today ranks higher.
        let rows = Leaderboard.placed([entry("X", streak: 5, done: 2),
                                       entry("Y", streak: 5, done: 4)])
        XCTAssertEqual(rows.map(\.entry.name), ["Y", "X"])
        XCTAssertEqual(rows.map(\.place), [1, 2])
    }

    func testTheLastTieBreakIsTheAccountWhichNeverChanges() {
        // Same streak and same prayers today → the account's id, whatever the name.
        let rows = Leaderboard.placed([entry("Amy", streak: 5, done: 3, id: "u2"),
                                       entry("Zoe", streak: 5, done: 3, id: "u1")])
        XCTAssertEqual(rows.map(\.entry.name), ["Zoe", "Amy"])
    }

    /// Three people with the same streak, each looking at their own phone.
    func testEveryoneSeesTheSameOrder() {
        for (prayed, order) in [([2, 2, 2], ["u1", "u2", "u3"]), ([0, 3, 3], ["u2", "u3", "u1"])] {
            let people = zip(["u1", "u2", "u3"], prayed).map { ($0, $1) }
            for me in people.map(\.0) {
                let seen = people.map { account, done in
                    var row = entry(account == me ? "You" : "Friend \(account)", streak: 5, done: done,
                                    isYou: account == me, id: account == me ? "you" : account)
                    if account == me { row.account = account }
                    return row
                }
                XCTAssertEqual(Leaderboard.placed(seen).map { $0.entry.account ?? $0.entry.id }, order, "for \(me)")
                let widget = WidgetLeaderboard.ranked(seen.map { LeaderboardSnapshot.entry($0, photo: nil, day: "2026-12-28") })
                XCTAssertEqual(widget.map { $0.entry.account ?? $0.entry.id }, order, "in the widget of \(me)")
            }
        }
    }

    /// Friends don't see how many I prayed if I share only the streak, so it can't put me first
    /// on my phone only.
    func testWhatIDontShareDoesntDecideMyPlace() {
        var mine = entry("You", streak: 5, done: 5, isYou: true, privacy: .streakOnly, id: "you")
        mine.account = "u2"
        let rows = Leaderboard.placed([mine, entry("Zoe", streak: 5, done: 1, id: "u9")])
        XCTAssertEqual(rows.map(\.entry.name), ["Zoe", "You"])
        let widget = WidgetLeaderboard.ranked(rows.map { LeaderboardSnapshot.entry($0.entry, photo: nil, day: "2026-12-28") })
        XCTAssertEqual(widget.map(\.entry.name), ["Zoe", "You"])
        XCTAssertEqual(widget.last?.entry.prayed, Set(Prayer.allCases), "my own circles still show")
    }

    func testYouRankedInTheMiddle() {
        let rows = Leaderboard.placed([entry("Hana", streak: 8),
                                       entry("You", streak: 5, isYou: true),
                                       entry("Leo", streak: 2)])
        XCTAssertEqual(rows.map(\.entry.name), ["Hana", "You", "Leo"])
        XCTAssertEqual(rows.first { $0.entry.isYou }?.place, 2)
    }

    func testStreakOnlyFriendsRankedNormally() {
        // Streak-only friends still show their streak, so they're ranked by
        // streak like everyone else — not moved to the bottom.
        let rows = Leaderboard.placed([entry("Pat", streak: 9),
                                       entry("Zed", streak: 100, privacy: .streakOnly),
                                       entry("Qis", streak: 4)])
        XCTAssertEqual(rows.map(\.entry.name), ["Zed", "Pat", "Qis"])
        XCTAssertEqual(rows.map(\.place), [1, 2, 3])
    }

    func testEveryRowGetsAContiguousRank() {
        // A mix of full, streak-only and You — all numbered 1…N by streak.
        let rows = Leaderboard.placed([entry("A", streak: 5),
                                       entry("B", streak: 3, privacy: .streakOnly),
                                       entry("C", streak: 8),
                                       entry("You", streak: 4, isYou: true)])
        XCTAssertEqual(rows.map(\.entry.name), ["C", "A", "You", "B"])  // 8, 5, 4, 3
        XCTAssertEqual(rows.map(\.place), [1, 2, 3, 4])
    }

    func testEmptyAndSingle() {
        XCTAssertTrue(Leaderboard.placed([]).isEmpty)
        let one = Leaderboard.placed([entry("Solo", streak: 0)])
        XCTAssertEqual(one.map(\.place), [1])
    }
}
