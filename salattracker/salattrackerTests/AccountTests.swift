//
//  AccountTests.swift
//  salattrackerTests
//
//  A new account from its first moment (time zone, what friends can see), logging out so
//  that no nudge comes any more, and my profile without internet. Against stand-ins for
//  the server that is live before 1.5 and the one that comes with it.
//

import XCTest
@testable import salattracker

/// What signing up and logging in leaves on the phone for the accounts of the tests.
@MainActor
enum TestAccounts {
    static func forget(_ accounts: String...) {
        for account in accounts {
            OpenPrivacyChoice(account: account).close()
            SavedProfile.file(of: account).forget()
            SavedFriends(account: account).forget()
        }
        SharedKeychain.unsentLogouts = []
    }
}

@MainActor
private final class FakePhone: PushPhone {
    private(set) var isRegistered = false
    func askForNotifications() async -> Bool { true }
    func register() { isRegistered = true }
    func unregister() { isRegistered = false }
}

@MainActor
final class AccountTests: XCTestCase {
    private let phone = FakePhone()
    private var restore: () -> Void = {}

    /// Everything a sign-in writes on this phone is put back afterwards.
    override func setUp() async throws {
        let (token, pending, user, logouts) = (SharedKeychain.token, SharedKeychain.pendingSignupToken,
                                               SharedKeychain.appleUserID, SharedKeychain.unsentLogouts)
        let group = AppGroup.defaults, saved = [SharedKeys.displayName, "authUsername", SharedKeys.leaderboard]
            .map { ($0, group.object(forKey: $0)) }
        let own = [PendingAuth.key, "hasCompletedOnboarding", PrivacyPolicy.acceptedKey]
            .map { ($0, UserDefaults.standard.object(forKey: $0)) }
        restore = {
            TestAccounts.forget("u7", "u8")
            SharedKeychain.token = token
            SharedKeychain.pendingSignupToken = pending
            SharedKeychain.appleUserID = user
            SharedKeychain.unsentLogouts = logouts
            for (key, value) in saved { group.set(value, forKey: key) }
            for (key, value) in own { UserDefaults.standard.set(value, forKey: key) }
        }
        TestAccounts.forget("u7", "u8")
        PendingAuth.clear()
        SharedKeychain.token = nil
        SharedKeychain.appleUserID = nil
        UserDefaults.standard.set(0, forKey: PrivacyPolicy.acceptedKey)
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(StubServer.self)
        restore()
    }

    // MARK: The servers

    private enum Server { case live, new }
    private var offset: Int { TimeZone.current.secondsFromGMT() / 60 }

    private func me(_ server: Server, _ user: String = "u7", privacy: String? = nil, sees: String = "streak_only",
                    code: String = "777777", known: Bool = false) -> (Int, String) {
        let choice = privacy.map { #","friendPrivacy":"\#($0)""# } ?? ""
        let more = server == .live ? "" : #","friendsSee":"\#(privacy ?? sees)""# + (known ? #","tzOffset":\#(offset)"# : "")
        return (200, #"{"username":"\#(user)","friendCode":"\#(code)","email":"a@b.co","emailVerified":true,"displayName":"Noor","avatar":"AQID"\#(choice)\#(more)}"#)
    }

    private func start(_ server: Server, _ more: [String: (Int, String)] = [:]) {
        var answers = ["GET /me": me(server), "GET /records": (200, #"{"records":{}}"#), "POST /logout": (204, ""),
                       "POST /signup/start": (200, "{}"), "PUT /privacy": (200, "{}"), "PUT /device-token": (200, "{}"),
                       "POST /device-token": (200, "{}"), "DELETE /account": (204, ""),
                       "POST /display-name": (200, #"{"displayName":"Noor"}"#),
                       "POST /auth/login": (200, #"{"token":"second","username":"u7","email":"a@b.co","emailVerified":true}"#)]
        if server == .new { answers["PUT /time-zone"] = (200, "{}") }
        StubServer.start(answers.merging(more) { $1 })
    }

    private func manager() -> AuthManager { AuthManager(store: PrayerStore(), phone: phone) }

    private func signedUp(password: String? = "secret-7", as user: String = "u7") async throws -> AuthManager {
        let auth = manager()
        if let password { try await auth.signupStart(email: "A@b.co", password: password) }
        try await auth.completeSignup(token: "t-\(user)", username: user, friendCode: nil, email: "a@b.co",
                                      usesApple: password == nil, displayName: "Noor", photo: nil)
        return auth
    }

    /// The app was opened by someone who is logged in.
    private func opened(as user: String = "u7") async -> AuthManager {
        SharedKeychain.token = "t-\(user)"
        AppGroup.defaults.set(user, forKey: "authUsername")
        return manager()
    }

    private func eventually(_ what: String, file: StaticString = #filePath, line: UInt = #line,
                            _ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out: \(what)", file: file, line: line)
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(250)) }

    // MARK: The time zone after signing up by email

    /// The live server saves it only at a log-in.
    func testTheLiveServerLearnsTheTimeZoneOfANewAccount() async throws {
        start(.live)
        let auth = try await signedUp()
        await eventually("the second log-in is over") { StubServer.asked("POST /logout", by: "second") == 1 }
        let login = try XCTUnwrap(StubServer.bodies["POST /auth/login"])
        XCTAssertEqual(login["tzOffset"] as? Int, offset)
        XCTAssertEqual(login["password"] as? String, "secret-7")
        XCTAssertTrue(auth.isSignedIn)
        XCTAssertEqual(SharedKeychain.token, "t-u7", "still the login of the sign-up")
        XCTAssertEqual(StubServer.asked("POST /logout", by: "t-u7"), 0)
        await auth.sendTimeZone()
        await auth.refreshMe()
        XCTAssertEqual(StubServer.asked.count { $0 == "POST /auth/login" }, 1, "once is enough")
    }

    func testItIsTriedAgainIfTheInternetWentAway() async throws {
        start(.live, ["POST /auth/login": (503, "{}")])
        let auth = try await signedUp()
        await eventually("first try") { StubServer.asked.contains("POST /auth/login") }
        await settle()
        StubServer.answers["POST /auth/login"] = (200, #"{"token":"second","username":"u7"}"#)
        await auth.sendTimeZone()
        XCTAssertEqual(StubServer.asked("POST /logout", by: "second") + SharedKeychain.unsentLogouts.count, 1)
    }

    func testTheNewServerNeedsNoSecondLogIn() async throws {
        start(.new)
        let auth = try await signedUp()
        await eventually("said") { StubServer.asked("PUT /time-zone", by: "t-u7") > 0 }
        await auth.sendTimeZone()
        XCTAssertFalse(StubServer.asked.contains("POST /auth/login"))
    }

    /// Nothing to log in with: an account with Apple, or the app was closed while signing up.
    func testWithoutThePasswordNothingIsTried() async throws {
        start(.live)
        let auth = try await signedUp(password: nil)
        await eventually("asked") { auth.profileLoaded }
        await settle()
        XCTAssertFalse(StubServer.asked.contains("POST /auth/login"))
    }

    // MARK: What friends can see, after every sign-up

    func testEveryNewAccountIsAskedAndShowsOnlyTheStreakUntilThen() async throws {
        for server in [Server.live, .new] {
            start(server)
            let auth = try await signedUp()
            XCTAssertTrue(auth.asksPrivacy, "at once")
            await eventually("the server's answer") { auth.shownPrivacy == .streakOnly }
            await settle()
            XCTAssertTrue(auth.asksPrivacy)
            XCTAssertEqual(StubServer.asked("PUT /privacy", by: "t-u7"), server == .live ? 1 : 0,
                           "the new server does it by itself")
            if server == .live { XCTAssertEqual(StubServer.bodies["PUT /privacy"]?["mode"] as? String, "streak_only") }

            // They close the app and open it again.
            StubServer.answers["GET /me"] = me(server, privacy: server == .live ? "streak_only" : nil)
            let again = await opened()
            await eventually("opened again") { again.profileLoaded }
            XCTAssertTrue(again.asksPrivacy, "still not chosen")
            await again.setFriendPrivacy(.full)
            XCTAssertFalse(again.asksPrivacy)
            XCTAssertEqual(again.shownPrivacy, .full)
            XCTAssertEqual(StubServer.bodies["PUT /privacy"]?["mode"] as? String, "full")
            StubServer.answers["GET /me"] = me(server, privacy: "full")
            await again.refreshMe()
            XCTAssertFalse(again.asksPrivacy)
            TestAccounts.forget("u7")
        }
    }

    /// Two people, one phone.
    func testTheSecondNewAccountIsAskedToo() async throws {
        start(.live)
        let auth = try await signedUp()
        await eventually("the first") { auth.shownPrivacy == .streakOnly }
        await auth.setFriendPrivacy(.streakOnly)
        XCTAssertFalse(auth.asksPrivacy)
        auth.signOut()
        StubServer.answers["GET /me"] = me(.live, "u8")
        try await auth.completeSignup(token: "t-u8", username: "u8", friendCode: nil, email: "c@d.co",
                                      usesApple: false, displayName: "Sara", photo: nil)
        XCTAssertTrue(auth.asksPrivacy)
        await eventually("only the streak") { auth.shownPrivacy == .streakOnly }
        XCTAssertEqual(StubServer.asked("PUT /privacy", by: "t-u8"), 1)
        XCTAssertTrue(auth.asksPrivacy)
    }

    func testOlderAccountsStayAsTheyAre() async throws {
        for (server, privacy, shown) in [(Server.live, nil, FriendPrivacy.full), (.new, nil, .full),
                                         (.live, "streak_only", .streakOnly), (.new, "full", .full)] as [(Server, String?, FriendPrivacy)] {
            start(server, ["GET /me": me(server, privacy: privacy, sees: "full"),
                           "POST /auth/login": (200, #"{"token":"t-u7","username":"u7","email":"a@b.co","emailVerified":true}"#)])
            let auth = manager()
            try await auth.signIn(identifier: "a@b.co", password: "x")
            await settle()
            XCTAssertEqual(auth.shownPrivacy, shown)
            XCTAssertEqual(auth.asksPrivacy, privacy == nil, "asked once, as before")
            XCTAssertFalse(StubServer.asked.contains("PUT /privacy"), "nothing is changed for them")
            TestAccounts.forget("u7")
        }
    }

    // MARK: Logging out

    func testLoggingOutWithoutInternet() async {
        start(.new, ["GET /me": me(.new, privacy: "full", known: true)])
        let auth = await opened()
        await eventually("registered") { phone.isRegistered && auth.profileLoaded }
        PushRegistrar.shared.deliver("phone-token")
        StubServer.isOffline = true
        auth.signOut()
        XCTAssertFalse(phone.isRegistered, "iOS shows none any more, at once")
        await settle()
        XCTAssertEqual(SharedKeychain.unsentLogouts, ["t-u7"], "kept until the server knows")
        XCTAssertTrue(auth.isBehind)

        // The app was closed; later there is internet again.
        let later = manager()
        XCTAssertFalse(later.isSignedIn)
        XCTAssertTrue(later.isBehind)
        await settle()
        XCTAssertEqual(SharedKeychain.unsentLogouts, ["t-u7"])
        StubServer.isOffline = false
        await later.catchUp()
        XCTAssertEqual(StubServer.asked("POST /logout", by: "t-u7"), 1)
        XCTAssertEqual(SharedKeychain.unsentLogouts, [])
        XCTAssertFalse(later.isBehind)
    }

    func testAServerThatIsAsleepIsToldLater() async {
        start(.new, ["POST /logout": (503, "{}")])
        let auth = await opened()
        auth.signOut()
        await eventually("tried") { StubServer.asked.contains("POST /logout") }
        await settle()
        XCTAssertEqual(SharedKeychain.unsentLogouts, ["t-u7"])
        StubServer.answers["POST /logout"] = (401, "{}")
        await auth.catchUp()
        XCTAssertEqual(SharedKeychain.unsentLogouts, [], "it doesn't know this login any more")
    }

    func testLoggingInAgainBringsNudgesBack() async throws {
        start(.new, ["POST /auth/login": (200, #"{"token":"t-u7","username":"u7","email":"a@b.co","emailVerified":true}"#)])
        let auth = await opened()
        await eventually("registered") { phone.isRegistered }
        auth.signOut()
        XCTAssertFalse(phone.isRegistered)
        try await auth.signIn(identifier: "a@b.co", password: "x")
        await eventually("registered again") { phone.isRegistered }
    }

    func testDeletingTheAccountStopsNudgesToo() async {
        start(.new)
        let auth = await opened()
        await eventually("registered") { phone.isRegistered && auth.profileLoaded }
        await auth.deleteAccount()
        XCTAssertNil(auth.errorMessage)
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertFalse(phone.isRegistered)
    }

    /// The real phone forgets the address nudges are sent to.
    func testThisPhoneForgetsItsPushAddress() {
        let before = PushRegistrar.shared.token
        PushRegistrar.shared.deliver("phone-token")
        ThisPhone().unregister()
        XCTAssertNil(PushRegistrar.shared.token)
        if let before { PushRegistrar.shared.deliver(before) }
    }

    // MARK: Without internet

    func testMyProfileIsThereWithoutInternetAndRefreshesByItself() async {
        start(.new, ["GET /me": me(.new, privacy: "streak_only", known: true)])
        let first = await opened()
        await eventually("loaded") { first.profileLoaded }

        StubServer.isOffline = true
        let auth = await opened()
        XCTAssertEqual(auth.friendCode, "777777")
        XCTAssertEqual(auth.email, "a@b.co")
        XCTAssertEqual(auth.avatarData, Data([1, 2, 3]))
        XCTAssertEqual(auth.shownPrivacy, .streakOnly)
        XCTAssertEqual(auth.displayName, "Noor")
        XCTAssertFalse(auth.needsEmailSetup)
        XCTAssertFalse(auth.asksPrivacy)
        await settle()
        XCTAssertFalse(auth.profileLoaded)
        XCTAssertTrue(auth.isBehind)

        StubServer.isOffline = false
        StubServer.answers["GET /me"] = me(.new, privacy: "full", code: "888888", known: true)
        await auth.catchUp()
        XCTAssertEqual(auth.friendCode, "888888")
        XCTAssertEqual(auth.shownPrivacy, .full)
        XCTAssertFalse(auth.isBehind)
    }

    func testTheNextAccountNeverSeesTheProfileOfTheLast() async {
        start(.new, ["GET /me": me(.new, privacy: "full", known: true)])
        let auth = await opened()
        await eventually("loaded") { auth.profileLoaded }
        StubServer.isOffline = true
        auth.signOut()
        XCTAssertNil(SavedProfile.file(of: "u7").load(), "gone from the phone")
        for user in ["u8", "u7"] {
            let next = await opened(as: user)
            XCTAssertNil(next.friendCode)
            XCTAssertNil(next.email)
            XCTAssertNil(next.avatarData)
            XCTAssertNil(next.shownPrivacy)
        }
    }

    /// iOS keeps answers of servers in a file of its own unless it is told not to.
    func testNoAnswerOfTheServerStaysOnThePhone() async throws {
        start(.new, ["GET /me": me(.new, privacy: "full", known: true)])
        let auth = await opened()
        await eventually("loaded") { auth.profileLoaded }
        XCTAssertEqual(StubServer.fromMemory, [], "always asked, never answered from memory")
        XCTAssertEqual(URLCache.shared.diskCapacity, 0)
        XCTAssertEqual(URLCache.shared.memoryCapacity, 0)
    }

    func testWhatIChangeIsKept() async {
        start(.new, ["GET /me": me(.new, privacy: "full", known: true), "PUT /avatar": (200, "{}"), "POST /avatar": (200, "{}")])
        let auth = await opened()
        await eventually("loaded") { auth.profileLoaded }
        await auth.setFriendPrivacy(.streakOnly)
        try? await auth.updateDisplayName("Noor")
        StubServer.isOffline = true
        let again = await opened()
        XCTAssertEqual(again.shownPrivacy, .streakOnly)
    }

    func testNotAgainEachTimeSomeoneLooksAway() async {
        start(.new, ["GET /me": me(.new, privacy: "full", known: true)])
        let auth = await opened()
        await eventually("loaded") { auth.profileLoaded }
        await auth.catchUp()
        XCTAssertEqual(StubServer.asked("GET /me", by: "t-u7"), 1)
        await auth.catchUp(now: Date().addingTimeInterval(6 * 60))
        XCTAssertEqual(StubServer.asked("GET /me", by: "t-u7"), 2, "but after a while")
    }

    // MARK: The phone

    func testTheInternetIsBack() {
        let connection = Connection(isWatching: false)
        connection.changed(isOnline: true)
        XCTAssertEqual(connection.returns, 0, "it was never away")
        connection.changed(isOnline: false)
        connection.changed(isOnline: false)
        XCTAssertEqual(connection.returns, 0)
        connection.changed(isOnline: true)
        connection.changed(isOnline: true)
        XCTAssertEqual(connection.returns, 1)
    }

    func testANudgeShowsWhileTheAppIsOpen() {
        XCTAssertEqual(AppDelegate.presentation(id: "anything", isFromServer: true), [.banner, .list, .sound])
        XCTAssertEqual(AppDelegate.presentation(id: StreakReminder.id, isFromServer: false), [.banner, .list, .sound])
        XCTAssertEqual(AppDelegate.presentation(id: "prayer-fajr", isFromServer: false), [], "quiet, as before")
    }
}
