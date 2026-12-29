//
//  WidgetLeaderboardTests.swift
//  salattrackerTests
//
//  The widget leaderboard shows 3 rows: the top 3, or the top 2 and "you". And whose
//  prayers of today it may show.
//

import XCTest
@testable import salattracker

@MainActor
final class WidgetLeaderboardTests: XCTestCase {

    private func entry(_ id: String, streak: Int, count: Int = 0, you: Bool = false) -> LeaderEntry {
        LeaderEntry(id: id, name: id, streak: streak, completedCount: count, isYou: you)
    }

    /// The 3 rows to show.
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

    func testMeBelowTheTopShowsTopTwoAndMeWithMyRealPlace() {
        let e = [entry("a", streak: 50), entry("b", streak: 45), entry("c", streak: 40),
                 entry("d", streak: 35), entry("me", streak: 30, you: true),
                 entry("f", streak: 25), entry("g", streak: 20)]
        let rows = window(e, meID: "me")
        XCTAssertEqual(rows.map(\.entry.id), ["a", "b", "me"])
        XCTAssertEqual(rows.map(\.rank), [1, 2, 5])
    }

    func testMeFourthAndLast() {
        let e = [entry("a", streak: 50), entry("b", streak: 40),
                 entry("c", streak: 30), entry("me", streak: 20, you: true)]
        let rows = window(e, meID: "me")
        XCTAssertEqual(rows.map(\.entry.id), ["a", "b", "me"])
        XCTAssertEqual(rows.map(\.rank), [1, 2, 4])
    }

    // A streak of 0 is still a place.
    func testMeLastWithoutAStreak() {
        let e = (1...20).map { entry("f\($0)", streak: $0) } + [entry("me", streak: 0, you: true)]
        XCTAssertEqual(window(e, meID: "me").map(\.rank), [1, 2, 21])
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

    func testTieBrokenByPrayersTodayThenAccount() {
        // Same streak: more prayers today wins; then the account's id.
        let e = [entry("me", streak: 10, count: 1, you: true),
                 entry("zoe", streak: 10, count: 3),
                 entry("amy", streak: 10, count: 1)]
        let rows = WidgetLeaderboard.ranked(e)
        XCTAssertEqual(rows.map(\.entry.id), ["zoe", "amy", "me"])
    }

    // The bars and flames of all rows line up on the longest number.
    func testWidestStreak() {
        XCTAssertEqual(WidgetLeaderboard.widestStreak([.row(LeaderRow(entry: entry("a", streak: 7), rank: 2)),
                                                       .row(LeaderRow(entry: entry("b", streak: 365), rank: 1)),
                                                       .addFriend]), 365)
        XCTAssertEqual(WidgetLeaderboard.widestStreak([.addFriend]), 0)
    }

    // MARK: Whose prayers are shown

    private func friend(_ privacy: FriendPrivacy, you: Bool = false) -> LeaderEntry {
        let friend = StreakEntry(id: "bilal", name: "bilal", streak: 9, completedToday: [.fajr, .asr],
                                 isYou: you, privacy: privacy)
        return LeaderboardSnapshot.entry(friend, photo: nil, day: "2026-12-25")
    }

    func testFriendsWhoSharePrayersShowThem() {
        XCTAssertEqual(friend(.full).prayed, [.fajr, .asr])
    }

    // No bars at all, not five empty ones: those would say "prayed nothing".
    func testFriendsWhoShareOnlyTheirStreakShowNoPrayers() {
        XCTAssertNil(friend(.streakOnly).prayed)
        XCTAssertNil(friend(.streakOnly).seen(on: "2026-12-26").prayed)
    }

    /// Saved while it was still the 25th here and already the 26th where they are.
    func testAFriendWhoseDayBeganBeforeMine() {
        var bilal = StreakEntry(id: "bilal", name: "bilal", streak: 9, completedToday: [.fajr], isYou: false)
        bilal.today = "2026-12-26"
        let row = LeaderboardSnapshot.entry(bilal, photo: nil, day: "2026-12-25")
        XCTAssertEqual(row.seen(on: "2026-12-26").prayed, [.fajr], "still their today")
        XCTAssertFalse(row.isWaiting(on: "2026-12-26"))
        XCTAssertEqual(row.seen(on: "2026-12-27").prayed, [])
        XCTAssertTrue(row.isWaiting(on: "2026-12-27"))
    }

    /// The list that 1.5 build 1 left on the phone.
    func testAnOlderSavedListStillOpens() throws {
        let old = #"[{"id":"you","name":"You","streak":3,"completedCount":1,"isYou":true,"prayed":["fajr"],"day":"2026-12-25"}]"#
        let rows = try JSONDecoder().decode([LeaderEntry].self, from: Data(old.utf8))
        XCTAssertEqual(rows.first?.prayed, [.fajr])
        XCTAssertEqual(rows.first?.countForOrder, 1)
    }

    func testMyOwnPrayersAlwaysShow() {
        XCTAssertEqual(friend(.streakOnly, you: true).prayed, [.fajr, .asr])
    }

    func testANewDayStartsEmpty() {
        let friend = friend(.full)
        XCTAssertEqual(friend.seen(on: "2026-12-25"), friend)
        let tomorrow = friend.seen(on: "2026-12-26")
        XCTAssertEqual(tomorrow.prayed, [])
        XCTAssertEqual(tomorrow.completedCount, 0)
        XCTAssertEqual(tomorrow.streak, 9)
    }

    // The list an older app version saved is still there right after the update.
    func testListSavedByAnOlderVersion() throws {
        let old = #"[{"id":"a","name":"amina","streak":12,"completedCount":3,"isYou":false,"avatarFile":"a.jpg"}]"#
        let list = try JSONDecoder().decode([LeaderEntry].self, from: Data(old.utf8))
        XCTAssertEqual(list, [LeaderEntry(id: "a", name: "amina", streak: 12, completedCount: 3, isYou: false,
                                          avatarFile: "a.jpg")])
        XCTAssertNil(list[0].seen(on: "2026-12-26").prayed)
    }

    func testPhotosAreSavedSmall() throws {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600), format: format).jpegData(withCompressionQuality: 0.9) {
            UIColor.orange.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 900, height: 600))
        }
        let small = try XCTUnwrap(LeaderboardSnapshot.thumbnailJPEG(photo).flatMap(UIImage.init(data:)))
        XCTAssertEqual(small.size, CGSize(width: 144, height: 96))
        XCTAssertNil(LeaderboardSnapshot.thumbnailJPEG(nil))
    }
}
