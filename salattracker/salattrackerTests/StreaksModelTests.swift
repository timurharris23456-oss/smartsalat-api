//
//  StreaksModelTests.swift
//  salattrackerTests
//
//  Loading friends, the saved list for when there is no internet, a new day at midnight,
//  nudges, requests, and removing, reporting and blocking, against a made-up server.
//

import Combine
import XCTest
@testable import salattracker

@MainActor
final class StreaksModelTests: XCTestCase {
    private let account = "me@test"
    private let now = StreakTest.day(24, 17)
    private var defaults: UserDefaults!
    private var folder: URL!
    private var server: FakeFriends!

    override func setUp() {
        defaults = UserDefaults(suiteName: "StreaksModelTests")
        defaults.removePersistentDomain(forName: "StreaksModelTests")
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("StreaksModelTests-\(UUID().uuidString)")
        server = FakeFriends()
        server.list = [friend("ahmed", 64, [.fajr, .maghrib]), friend("yusuf", 39, [.fajr])]
        server.asking = [FriendRequest(id: "sara", name: "Sara")]
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: "StreaksModelTests")
        try? FileManager.default.removeItem(at: folder)
    }

    private func friend(_ id: String, _ streak: Int, _ prayed: Set<Prayer> = []) -> StreakEntry {
        StreakEntry(id: id, name: id, streak: streak, completedToday: prayed)
    }

    private func model(now: Date? = nil, onLoaded: @escaping ([StreakEntry]) -> Void = { _ in }) -> StreaksModel {
        StreaksModel(service: server, account: account, defaults: defaults, folder: folder,
                     retryAfter: .milliseconds(1), now: now ?? self.now, onLoaded: onLoaded)
    }

    private func loaded() async -> StreaksModel {
        let model = model()
        await model.load(now: now)
        return model
    }

    // MARK: Loading

    func testLoading() async {
        var published: [StreakEntry] = []
        let model = model { published = $0 }
        XCTAssertEqual(model.state, .loading)
        await model.load(now: now)
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.friends, server.list)
        XCTAssertEqual(model.requests, server.asking)
        XCTAssertNil(model.note)
        XCTAssertEqual(published, server.list, "the widgets get it too")
    }

    func testASleepingServerIsTriedAgain() async {
        server.failures = [.unreachable, .unreachable]
        let model = await loaded()
        XCTAssertEqual(model.state, .loaded)
        XCTAssertNil(model.note)
        XCTAssertEqual(server.calls.filter { $0 == "friends" }.count, 3)
    }

    func testNoInternetAndNothingSaved() async {
        server.isOffline = true
        let model = await loaded()
        XCTAssertEqual(model.state, .failed)
        XCTAssertEqual(server.calls, ["friends"], "no point in trying again at once")
        server.isOffline = false
        await model.load(now: now)
        XCTAssertEqual(model.state, .loaded)
    }

    func testNoInternetShowsTheLastSavedListWithANote() async {
        _ = await loaded()
        server.isOffline = true
        let later = model()
        XCTAssertEqual(later.state, .loaded, "there before anything was asked")
        XCTAssertEqual(later.friends, server.list)
        XCTAssertEqual(later.requests, server.asking)
        await later.load(now: now)
        XCTAssertEqual(later.friends, server.list)
        XCTAssertEqual(later.note, .offline)
        server.isOffline = false
        await later.load(now: now)
        XCTAssertNil(later.note)
    }

    func testAServerThatNeverAnswers() async {
        _ = await loaded()
        server.failures = Array(repeating: .unreachable, count: 4)
        let later = model()
        await later.load(now: now)
        XCTAssertEqual(later.note, .unreachable)
        XCTAssertEqual(later.friends, server.list)
    }

    /// The note comes with the first try that fails, not with the last one.
    func testTheNoteDoesntWaitForAllTries() async {
        _ = await loaded()
        server.failures = [.unreachable]
        let later = StreaksModel(service: server, account: account, defaults: defaults, folder: folder,
                                 retryAfter: .seconds(60), now: now)
        let loading = Task { await later.load(now: now) }
        for _ in 0..<100 where later.note == nil { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(later.note, .unreachable)
        XCTAssertEqual(later.friends.map(\.id), ["ahmed", "yusuf"])
        loading.cancel()
    }

    /// Connected, but nothing comes back at all.
    func testTheNoteComesWithoutAnyAnswer() async {
        _ = await loaded()
        server.silence = .seconds(60)
        let later = StreaksModel(service: server, account: account, defaults: defaults, folder: folder,
                                 noteAfter: .milliseconds(20), now: now)
        let loading = Task { await later.load(now: now) }
        for _ in 0..<100 where later.note == nil { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(later.note, .unreachable)
        loading.cancel()
    }

    func testAListThatHasJustComeNeedsNoNoteForOneHiccup() async {
        let model = await loaded()
        var notes: [StreaksModel.Note?] = []
        let watching = model.$note.sink { notes.append($0) }
        server.failures = [.unreachable]
        await model.load(now: now.addingTimeInterval(60))
        XCTAssertTrue(notes.allSatisfy { $0 == nil })
        watching.cancel()
    }

    func testRequestsThatFailKeepTheOldOnes() async {
        let model = await loaded()
        server.requestsFail = true
        await model.load(now: now)
        XCTAssertEqual(model.requests, server.asking)
        XCTAssertEqual(model.state, .loaded)
    }

    // MARK: Who hasn't prayed yet

    func testOnlyTheServersAnswerSaysWhoHasntPrayed() async {
        let model = model()
        XCTAssertFalse(model.knowsToday)
        await model.load(now: now)
        XCTAssertTrue(model.knowsToday)
    }

    func testTheSavedListWaitsForTheAnswer() async {
        _ = await loaded()
        let later = model()
        XCTAssertFalse(later.knowsToday, "they can have prayed since")
        await later.load(now: now)
        XCTAssertTrue(later.knowsToday)
    }

    func testWithoutInternetTodaysListCountsAsSaved() async {
        _ = await loaded()
        server.isOffline = true
        let today = model()
        await today.load(now: now)
        XCTAssertTrue(today.knowsToday, "the note says that it is the last saved list")
        let tomorrow = StreakTest.day(25, 13)
        let nextDay = model(now: tomorrow)
        await nextDay.load(now: tomorrow)
        XCTAssertEqual(nextDay.note, .offline)
        XCTAssertFalse(nextDay.knowsToday, "yesterday's list says nothing about today")
    }

    func testComingBackAfterAWhile() async {
        let model = await loaded()
        server.isOffline = true
        var seen: [Bool] = []
        let watching = model.$knowsToday.sink { seen.append($0) }
        await model.load(now: now.addingTimeInterval(60))
        XCTAssertFalse(seen.contains(false), "no flicker when it was just loaded")
        await model.load(now: now.addingTimeInterval(3 * 3600))
        XCTAssertTrue(seen.contains(false), "three hours later it waits for the answer")
        watching.cancel()
    }

    func testMidnightStartsWaiting() async {
        let model = await loaded()
        server.isOffline = true
        await model.dayChanged()
        XCTAssertFalse(model.knowsToday)
    }

    // MARK: Saved list

    func testASavedListFromYesterdayKnowsNothingAboutToday() async {
        server.list[0].nudgedToday = [.maghrib]
        _ = await loaded()
        let nextDay = model(now: StreakTest.day(25, 0, 1))
        XCTAssertEqual(nextDay.friends.map(\.streak), [64, 39])
        XCTAssertEqual(nextDay.friends.map(\.rank), [.platinum, .gold])
        XCTAssertTrue(nextDay.friends.allSatisfy { $0.completedToday.isEmpty && $0.nudgedToday.isEmpty })
    }

    func testMidnightWhileThePageIsOpen() async {
        let model = await loaded()
        server.isOffline = true
        await model.dayChanged()
        XCTAssertTrue(model.friends.allSatisfy(\.completedToday.isEmpty))
        XCTAssertEqual(model.friends.map(\.streak), [64, 39])
    }

    func testSavedListsAreKeptApartAndForgotten() async {
        _ = await loaded()
        let mine = SavedFriends(account: account, folder: folder)
        XCTAssertNotNil(mine.load(now: now))
        XCTAssertNil(SavedFriends(account: "someone/../else", folder: folder).load(now: now))
        mine.forget()
        XCTAssertNil(mine.load(now: now))
        XCTAssertEqual(model().state, .loading)
    }

    func testABrokenSavedListIsIgnored() throws {
        let saved = SavedFriends(account: account, folder: folder)
        saved.save(.init(day: "2026-12-24", friends: [], requests: []))
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        try Data("{".utf8).write(to: file)
        XCTAssertNil(saved.load(now: now))
    }

    /// Tomorrow has begun in Karachi, and yusuf prayed Fajr there before my midnight.
    func testAFriendWhoseDayBeganBeforeMine() async {
        server.list[1].today = "2026-12-25"
        server.list[0].today = "2026-12-24"
        let model = await loaded()
        let midnight = StreakTest.day(25, 0, 1)
        server.isOffline = true
        await model.dayChanged(now: midnight)
        XCTAssertEqual(model.friends.map(\.completedToday), [[], [.fajr]])
        XCTAssertEqual(self.model(now: midnight).friends.map(\.completedToday), [[], [.fajr]], "saved, too")
        XCTAssertEqual(self.model(now: StreakTest.day(26, 0, 1)).friends.map(\.completedToday), [[], []])
    }

    // MARK: Nudging

    /// Tomorrow has begun where yusuf is, so his row is empty again. The server that is
    /// live before 1.5 would let the nudge through.
    func testNoNudgeForWhatTheyPrayedBeforeTheirMidnight() async {
        let model = await loaded()
        server.months["2026-12"] = .init(username: "yusuf", month: "2026-12", days: ["2026-12-24": 2], total: 2,
                                         prayers: ["2026-12-24": ["fajr", "maghrib"]])
        await model.nudge("yusuf", for: .maghrib, now: now)
        XCTAssertFalse(server.calls.contains { $0.hasPrefix("nudge") })
        XCTAssertEqual(model.problem, "yusuf already prayed Maghrib.")
        XCTAssertFalse(model.friends[1].nudgedToday.contains(.maghrib))
        await model.nudge("yusuf", for: .isha, now: now)
        XCTAssertTrue(server.calls.contains("nudge yusuf isha"))
    }

    /// The new server decides it by itself.
    func testTheNewServerIsntAskedForTheCalendarBeforeANudge() async {
        server.list[1].canNudge = [.maghrib]
        let model = await loaded()
        await model.nudge("yusuf", for: .maghrib, now: now)
        XCTAssertTrue(server.calls.contains("nudge yusuf maghrib"))
        XCTAssertFalse(server.calls.contains { $0.hasPrefix("calendar") })
    }

    func testANudgeAtNightIsTakenBackAndSaysWhy() async {
        let model = await loaded()
        server.nudgeError = .server("It's night where your friend is. Try again later.", status: 403)
        await model.nudge("yusuf", for: .maghrib)
        XCTAssertFalse(model.friends[1].nudgedToday.contains(.maghrib))
        XCTAssertEqual(model.problem, "It's night where your friend is. Try again later.")
    }

    func testANudgeIsSentOnce() async {
        let model = await loaded()
        await model.nudge("yusuf", for: .maghrib)
        await model.nudge("yusuf", for: .maghrib)
        await model.nudge("ahmed", for: .maghrib)
        XCTAssertEqual(server.calls.filter { $0.hasPrefix("nudge") }, ["nudge yusuf maghrib"], "ahmed prayed already")
        XCTAssertTrue(model.friends[1].nudgedToday.contains(.maghrib))
        XCTAssertNil(model.problem)
    }

    func testANudgeThatDoesntGetThroughIsTakenBack() async {
        let model = await loaded()
        server.isOffline = true
        await model.nudge("yusuf", for: .maghrib)
        XCTAssertFalse(model.friends[1].nudgedToday.contains(.maghrib))
        XCTAssertEqual(model.problem, "No internet. Your nudge wasn't sent.")
    }

    func testANudgeSentBeforeFromAnotherPhone() async {
        let model = await loaded()
        server.list[1].nudgedToday = [.maghrib]
        server.nudgeError = .server("Already nudged", status: 409)
        await model.nudge("yusuf", for: .maghrib)
        XCTAssertNil(model.problem)
        XCTAssertTrue(model.friends[1].nudgedToday.contains(.maghrib))
    }

    // MARK: Remove, report, block

    func testRemoving() async {
        let model = await loaded()
        await model.part(from: "yusuf", .remove)
        XCTAssertEqual(model.friends.map(\.id), ["ahmed"])
        XCTAssertTrue(server.calls.contains("remove yusuf"))
        XCTAssertFalse(server.calls.contains("report yusuf"))
    }

    func testReportingAlsoRemoves() async {
        let model = await loaded()
        await model.part(from: "yusuf", .report)
        XCTAssertEqual(server.calls.filter { $0.hasSuffix("yusuf") }, ["report yusuf", "remove yusuf"])
        XCTAssertEqual(model.friends.map(\.id), ["ahmed"])
    }

    func testRemovingWithoutInternetPutsThemBack() async {
        let model = await loaded()
        server.isOffline = true
        await model.part(from: "ahmed", .remove)
        XCTAssertEqual(model.friends.map(\.id), ["ahmed", "yusuf"])
        XCTAssertNotNil(model.problem)
    }

    func testABlockedPersonStaysAway() async {
        let model = await loaded()
        await model.part(from: "yusuf", .block)
        server.asking.append(FriendRequest(id: "yusuf", name: "yusuf"))
        await model.load(now: now)
        XCTAssertEqual(model.requests.map(\.id), ["sara"])
        for _ in 0..<50 where !server.calls.contains("decline yusuf") { await Task.yield() }
        XCTAssertTrue(server.calls.contains("decline yusuf"))
        // Asking them by their code lets them back in.
        server.codes = ["583267": "yusuf"]
        let problem = await model.add(code: "583267")
        XCTAssertNil(problem)
        XCTAssertFalse(BlockedFriends(account: account, defaults: defaults).contains("yusuf"))
    }

    // MARK: Requests and codes

    /// An older server leaves the other request when both asked and one said yes.
    func testSomeoneWhoIsAFriendAlreadyIsntAskingAnyMore() async {
        server.asking.append(FriendRequest(id: "yusuf", name: "yusuf"))
        let model = await loaded()
        XCTAssertEqual(model.requests.map(\.id), ["sara"])
        for _ in 0..<50 where !server.calls.contains("decline yusuf") { await Task.yield() }
        XCTAssertTrue(server.calls.contains("decline yusuf"), "gone for good")
        XCTAssertFalse(server.calls.contains("remove yusuf"))
        XCTAssertEqual(model.friends.map(\.id), ["ahmed", "yusuf"])
    }

    func testAccepting() async {
        let model = await loaded()
        await model.answer(FriendRequest(id: "sara", name: "Sara"), accept: true)
        XCTAssertTrue(model.requests.isEmpty)
        XCTAssertEqual(model.friends.map(\.id), ["ahmed", "yusuf", "sara"])
    }

    func testDeclining() async {
        let model = await loaded()
        await model.answer(FriendRequest(id: "sara", name: "Sara"), accept: false)
        XCTAssertTrue(model.requests.isEmpty)
        XCTAssertEqual(model.friends.count, 2)
        XCTAssertTrue(server.calls.contains("decline sara"))
    }

    func testAnAnswerThatDoesntGetThroughBringsTheRequestBack() async {
        let model = await loaded()
        server.isOffline = true
        await model.answer(FriendRequest(id: "sara", name: "Sara"), accept: true)
        XCTAssertEqual(model.requests.map(\.id), ["sara"])
        XCTAssertNotNil(model.problem)
    }

    func testAFriendsMonthSaysWhichPrayersWhenTheServerDoes() async throws {
        let model = await loaded()
        let december = PrayerMonth(day: "2026-12-24")
        let days = ["2026-12-03": 2, "2026-12-04": 5]
        server.months["2026-12"] = .init(username: "yusuf", month: "2026-12", days: days, total: 7,
                                         prayers: ["2026-12-03": ["fajr", "isha"], "2026-12-04": Prayer.allCases.map(\.rawValue)])
        var answer = try await model.days(of: "yusuf", in: december)
        XCTAssertEqual(answer, ["2026-12-03": .these([.fajr, .isha]), "2026-12-04": .these(Set(Prayer.allCases))])
        XCTAssertEqual(server.calls.last, "calendar yusuf 2026-12")

        // An older server says only how many.
        server.months["2026-12"] = .init(username: "yusuf", month: "2026-12", days: days, total: 7)
        answer = try await model.days(of: "yusuf", in: december)
        XCTAssertEqual(answer, ["2026-12-03": .some(2), "2026-12-04": .these(Set(Prayer.allCases))])
    }

    func testAWrongCodeSaysWhy() async {
        let model = await loaded()
        let problem = await model.add(code: "000000")
        XCTAssertEqual(problem, "No one has that code")
    }
}

/// A server that lives in the test.
@MainActor
final class FakeFriends: FriendsService {
    var list: [StreakEntry] = []
    var asking: [FriendRequest] = []
    var codes: [String: String] = [:]
    var isOffline = false
    /// How long it says nothing.
    var silence: Duration?
    var requestsFail = false
    /// What the next calls for the list answer with.
    var failures: [APIClient.APIError] = []
    var nudgeError: APIClient.APIError?
    var months: [String: APIClient.FriendCalendar] = [:]
    private(set) var calls: [String] = []

    private func call(_ name: String) throws {
        calls.append(name)
        if isOffline { throw APIClient.APIError.offline }
    }

    func friends() async throws -> [StreakEntry] {
        try call("friends")
        if let silence { try await Task.sleep(for: silence) }
        if !failures.isEmpty { throw failures.removeFirst() }
        return list
    }

    func friendRequests() async throws -> [FriendRequest] {
        try call("requests")
        if requestsFail { throw APIClient.APIError.unreachable }
        return asking
    }

    func addFriend(code: String) async throws -> String? {
        try call("add \(code)")
        guard let id = codes[code] else { throw APIClient.APIError.server("No one has that code", status: 404) }
        return id
    }

    func acceptFriend(_ username: String) async throws {
        try call("accept \(username)")
        asking.removeAll { $0.id == username }
        list.append(StreakEntry(id: username, name: username, streak: 0, completedToday: []))
    }

    func declineFriend(_ username: String) async throws {
        try call("decline \(username)")
        asking.removeAll { $0.id == username }
    }

    func removeFriend(_ username: String) async throws {
        try call("remove \(username)")
        list.removeAll { $0.id == username }
    }

    func reportFriend(_ username: String, reason: String) async throws { try call("report \(username)") }

    func nudge(username: String, prayer: String) async throws {
        try call("nudge \(username) \(prayer)")
        if let nudgeError { throw nudgeError }
        guard let index = list.firstIndex(where: { $0.id == username }), let prayer = Prayer(rawValue: prayer) else { return }
        list[index].nudgedToday.insert(prayer)
    }

    func calendar(for username: String, month: String) async throws -> APIClient.FriendCalendar {
        try call("calendar \(username) \(month)")
        return months[month] ?? .init(username: username, month: month, days: [:], total: 0)
    }
}
