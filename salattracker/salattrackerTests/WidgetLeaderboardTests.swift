//
//  WidgetLeaderboardTests.swift
//  salattrackerTests
//
//  The widget leaderboard shows 3 rows: which 3 depends on where "you" rank.
//

import XCTest
@testable import salattracker

@MainActor
final class WidgetLeaderboardTests: XCTestCase {

    private func entry(_ id: String, streak: Int, count: Int = 0, you: Bool = false) -> LeaderEntry {
        LeaderEntry(id: id, name: id, streak: streak, completedCount: count, isYou: you)
    }

    /// Ranked window of 3 rows around "me".
    private func window(_ entries: [LeaderEntry], meID: String) -> [LeaderRow] {
        WidgetLeaderboard.window(WidgetLeaderboard.ranked(entries), meID: meID)
    }

    func testMeRankedFirstShowsTopThree() {
        let e = [entry("me", streak: 50, you: true),
                 entry("a", streak: 40), entry("b", streak: 30),
                 entry("c", streak: 20), entry("d", streak: 10)]
        let rows = window(e, meID: "me")
        XCTAssertEqual(rows.map(\.entry.id), ["me", "a", "b"])
        XCTAssertEqual(rows.map(\.rank), [1, 2, 3])
    }

    func testMeRankedSecondShowsTopThree() {
        let e = [entry("a", streak: 50), entry("me", streak: 40, you: true),
                 entry("b", streak: 30), entry("c", streak: 20), entry("d", streak: 10)]
        let rows = window(e, meID: "me")
        XCTAssertEqual(rows.map(\.entry.id), ["a", "me", "b"])
        XCTAssertEqual(rows.first(where: { $0.entry.isYou })?.rank, 2)
    }

    func testMeRankedThirdShowsTopThree() {
        let e = [entry("a", streak: 50), entry("b", streak: 40),
                 entry("me", streak: 30, you: true),
                 entry("c", streak: 20), entry("d", streak: 10)]
        let rows = window(e, meID: "me")
        XCTAssertEqual(rows.map(\.entry.id), ["a", "b", "me"])
        XCTAssertEqual(rows.map(\.rank), [1, 2, 3])
    }

    func testMeInMiddleShowsNeighbours() {
        // 7 people; me is #5. Window = the one above me, me, the one below me.
        let e = [entry("a", streak: 50), entry("b", streak: 45), entry("c", streak: 40),
                 entry("d", streak: 35), entry("me", streak: 30, you: true),
                 entry("f", streak: 25), entry("g", streak: 20)]
        let rows = window(e, meID: "me")
        XCTAssertEqual(rows.map(\.entry.id), ["d", "me", "f"])
        XCTAssertEqual(rows.map(\.rank), [4, 5, 6])
    }

    func testMeLastShowsTwoAbovePlusMe() {
        let e = [entry("a", streak: 50), entry("b", streak: 40),
                 entry("c", streak: 30), entry("me", streak: 20, you: true)]
        let rows = window(e, meID: "me")
        XCTAssertEqual(rows.map(\.entry.id), ["b", "c", "me"])
        XCTAssertEqual(rows.map(\.rank), [2, 3, 4])
    }

    func testOnlyOneFriendPadsWithAddFriend() {
        let e = [entry("me", streak: 20, you: true), entry("a", streak: 40)]
        let slots = WidgetLeaderboard.slots(e, meID: "me")
        XCTAssertEqual(slots.count, 3)
        XCTAssertEqual(slots[2], .addFriend)
        if case let .row(top) = slots[0] { XCTAssertEqual(top.entry.id, "a") } else { XCTFail("expected a row") }
        XCTAssertFalse(WidgetLeaderboard.hasNoFriends(e))
    }

    func testNoFriendsShowsMeThenAddFriendSlots() {
        let e = [entry("me", streak: 5, you: true)]
        let slots = WidgetLeaderboard.slots(e, meID: "me")
        XCTAssertEqual(slots.count, 3)
        if case let .row(first) = slots[0] { XCTAssertTrue(first.entry.isYou) } else { XCTFail("expected my row") }
        XCTAssertEqual(slots[1], .addFriend)
        XCTAssertEqual(slots[2], .addFriend)
        XCTAssertTrue(WidgetLeaderboard.hasNoFriends(e))
    }

    func testTieBrokenByPrayersTodayThenName() {
        // Same streak: more prayers today wins; then name A–Z.
        let e = [entry("me", streak: 10, count: 1, you: true),
                 entry("zoe", streak: 10, count: 3),
                 entry("amy", streak: 10, count: 1)]
        let rows = WidgetLeaderboard.ranked(e)
        XCTAssertEqual(rows.map(\.entry.id), ["zoe", "amy", "me"])
    }
}
