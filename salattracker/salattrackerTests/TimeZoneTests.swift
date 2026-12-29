//
//  TimeZoneTests.swift
//  salattrackerTests
//
//  The server knows the phone's time zone, so friends see the right "today": from the
//  first moment of an account, and while someone stays logged in. With a stand-in for
//  the server; nothing here goes online.
//

import XCTest
@testable import salattracker

/// The phone's clock, set to wherever a test is.
@MainActor
private final class Phone {
    var offset: Int
    init(_ offset: Int) { self.offset = offset }
}

@MainActor
final class TimeZoneTests: XCTestCase {
    private let virginia = -300, virginiaInSummer = -240, karachi = 300
    private let saysIt = "PUT /time-zone"
    private lazy var phone = Phone(virginia)
    private var restore: () -> Void = {}

    /// Everything a sign-in writes on this phone is put back afterwards.
    override func setUp() async throws {
        let (token, pending, user, name) = (SharedKeychain.token, SharedKeychain.pendingSignupToken,
                                            SharedKeychain.appleUserID, SharedKeychain.appleName)
        let group = AppGroup.defaults, saved = [SharedKeys.displayName, "authUsername", SharedKeys.leaderboard]
            .map { ($0, group.object(forKey: $0)) }
        let own = [PendingAuth.key, "hasCompletedOnboarding", PrivacyPolicy.acceptedKey]
            .map { ($0, UserDefaults.standard.object(forKey: $0)) }
        restore = {
            SharedKeychain.token = token
            SharedKeychain.pendingSignupToken = pending
            SharedKeychain.appleUserID = user
            SharedKeychain.appleName = name
            for (key, value) in saved { group.set(value, forKey: key) }
            for (key, value) in own { UserDefaults.standard.set(value, forKey: key) }
        }
        PendingAuth.clear()
        SharedKeychain.token = nil
        SharedKeychain.appleUserID = nil
        UserDefaults.standard.set(0, forKey: PrivacyPolicy.acceptedKey)
        UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")   // no permission prompts
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(StubServer.self)
        restore()
        TestAccounts.forget("u9", "u10")
    }

    // MARK: The server and the phone

    /// `offset` is what the server has saved; nil is a server from before 1.5, which
    /// says nothing about it.
    private func me(_ offset: Int?) -> (Int, String) {
        (200, #"{"username":"u9","friendCode":"654321","email":"a@b.co","emailVerified":true,"displayName":"Noor""#
            + (offset.map { #","tzOffset":\#($0)}"# } ?? "}"))
    }

    private func manager(server offset: Int?, _ more: [String: (Int, String)] = [:]) -> AuthManager {
        StubServer.start(["GET /me": me(offset), "GET /records": (200, #"{"records":{}}"#), "POST /logout": (204, ""),
                          "POST /auth/login": (200, #"{"token":"t9","username":"u9","email":"a@b.co","emailVerified":true}"#),
                          saysIt: (200, "{}")].merging(more) { $1 })
        let phone = phone
        return AuthManager(store: PrayerStore(), api: APIClient(tzOffsetMinutes: { phone.offset }))
    }

    /// Someone already logged in opens the app.
    private func opened(server offset: Int?, _ more: [String: (Int, String)] = [:]) async -> AuthManager {
        SharedKeychain.token = "t9"
        AppGroup.defaults.set("u9", forKey: "authUsername")
        let auth = manager(server: offset, more)
        XCTAssertTrue(auth.isSignedIn)
        for _ in 0..<200 where !auth.profileLoaded { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(auth.profileLoaded)
        try? await Task.sleep(for: .milliseconds(150))
        return auth
    }

    private var said: [Int] { offsets(sentTo: saysIt, login: "Bearer t9") }

    private func offsets(sentTo name: String, login: String) -> [Int] {
        StubServer.sent.filter { $0.name == name && $0.login == login }.compactMap { $0.body["tzOffset"] as? Int }
    }

    // MARK: Signing up and logging in

    func testAnEmailSignUpSendsItWithTheCode() async throws {
        let auth = manager(server: nil, ["POST /signup/verify": (200, #"{"token":"t9","username":"u9","email":"a@b.co"}"#)])
        _ = try await auth.signupVerify(email: "a@b.co", code: "123456")
        let body = try XCTUnwrap(StubServer.bodies["POST /signup/verify"])
        XCTAssertEqual(body["tzOffset"] as? Int, virginia)
        XCTAssertEqual(Set(body.keys), ["email", "code", "tzOffset"], "and nothing else is new")
    }

    /// The name may be chosen later, and somewhere else.
    func testANewAccountSaysItAgainAfterTheNameStep() async throws {
        let auth = manager(server: nil, ["POST /display-name": (200, #"{"displayName":"Noor"}"#)])
        phone.offset = karachi
        try await auth.completeSignup(token: "t9", username: "u9", friendCode: nil, email: "a@b.co",
                                      usesApple: false, displayName: "Noor", photo: nil)
        for _ in 0..<100 where said.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(said, [karachi])
    }

    func testContinueWithAppleSendsIt() async throws {
        let auth = manager(server: virginia, ["POST /auth/apple": (200, #"""
            {"token":"t9","username":"u9","emailVerified":false,"displayName":"Noor","needsDisplayName":false,"hasPassword":false}
            """#)])
        let proof = AppleProof(userID: "apple-user", identityToken: "token", authorizationCode: "code", nonce: "n", name: nil)
        _ = try await auth.continueWithApple(proof)
        XCTAssertEqual(StubServer.bodies["POST /auth/apple"]?["tzOffset"] as? Int, virginia)
        XCTAssertEqual(said, [], "once is enough")
    }

    func testLoggingInWithAnEmailSendsIt() async throws {
        let auth = manager(server: virginia)
        try await auth.signIn(identifier: "a@b.co", password: "x")
        XCTAssertEqual(StubServer.bodies["POST /auth/login"]?["tzOffset"] as? Int, virginia)
        XCTAssertEqual(said, [])
    }

    // MARK: Staying logged in

    /// Signed up by email in 1.3, and never logged in since.
    func testAnAccountSavedAsZeroIsRepairedByOpeningTheApp() async {
        let auth = await opened(server: 0)
        XCTAssertEqual(said, [virginia])
        await auth.sendTimeZone()
        await auth.sendTimeZone()
        XCTAssertEqual(said, [virginia], "once is enough")
    }

    func testNothingIsSentWhileTheServerIsRight() async {
        let auth = await opened(server: virginia)
        await auth.sendTimeZone()
        XCTAssertEqual(said, [])
    }

    /// In London in winter, zero is right.
    func testZeroCanBeRight() async {
        phone.offset = 0
        _ = await opened(server: 0)
        XCTAssertEqual(said, [])
    }

    func testTheClocksChangeAndThenAJourney() async {
        let auth = await opened(server: virginia)
        phone.offset = virginiaInSummer
        await auth.sendTimeZone()
        await auth.sendTimeZone()
        phone.offset = karachi
        await auth.sendTimeZone()
        XCTAssertEqual(said, [virginiaInSummer, karachi])
    }

    /// The server that is live before this change: it says nothing about time zones and
    /// doesn't know the request. The app goes on as always, and tries again later.
    func testAServerThatDoesNotKnowThisYet() async {
        let auth = await opened(server: nil, [saysIt: (404, #"{"detail":"Not Found"}"#)])
        XCTAssertEqual(said, [virginia])
        XCTAssertTrue(auth.isSignedIn)
        XCTAssertNil(auth.errorMessage)
        StubServer.answers[saysIt] = (200, "{}")
        await auth.sendTimeZone()
        await auth.sendTimeZone()
        XCTAssertEqual(said, [virginia, virginia])
    }

    func testOneAtATimeAndTheNewestIsNeverLeftOut() async {
        let auth = await opened(server: virginia)
        phone.offset = virginiaInSummer
        let first = Task { await auth.sendTimeZone() }
        await Task.yield()
        phone.offset = karachi   // changed while the first was on its way
        await auth.sendTimeZone()
        await first.value
        XCTAssertEqual(said.last, karachi)
        XCTAssertLessThanOrEqual(said.count, 2)
    }

    func testTheNextAccountOnThisPhoneSaysItToo() async throws {
        let auth = await opened(server: 0)
        auth.signOut()
        phone.offset = karachi
        await auth.sendTimeZone()
        XCTAssertEqual(said, [virginia], "nobody is signed in")
        StubServer.answers["POST /auth/login"] = (200, #"{"token":"t10","username":"u10","email":"c@d.co","emailVerified":true}"#)
        try await auth.signIn(identifier: "c@d.co", password: "x")
        XCTAssertEqual(offsets(sentTo: saysIt, login: "Bearer t10"), [karachi], "the server still had zero for them")
    }

    // MARK: The phone's own

    func testItIsThePhonesTimeZoneInMinutes() {
        let offset = APIClient().tzOffsetMinutes()
        XCTAssertEqual(offset * 60, TimeZone.current.secondsFromGMT())
        XCTAssertTrue((-720...840).contains(offset), "what the server accepts")
    }
}
