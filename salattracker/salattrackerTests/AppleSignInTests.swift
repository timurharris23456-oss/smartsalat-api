//
//  AppleSignInTests.swift
//  salattrackerTests
//
//  Continue with Apple, from the tap to the name step or straight into the app,
//  with a stand-in for Apple's sheet and for the server. Nothing here goes online.
//

import AuthenticationServices
import XCTest
@testable import salattracker

/// Apple's sheet, answered at once.
@MainActor
private final class FakeApple: AppleIDProviding {
    enum Answer { case agrees(PersonNameComponents?), closes, fails }
    var answer: Answer = .agrees(nil)
    var state: ASAuthorizationAppleIDProvider.CredentialState? = .authorized
    private(set) var asked: [String] = []
    /// Runs when the sheet has been answered, before anyone hears of it.
    var onAnswer: () -> Void = {}

    func ask(nonce: String, wantsNameAndEmail: Bool) async throws -> AppleProof? {
        asked.append(wantsNameAndEmail ? nonce : "\(nonce) only confirming")
        defer { onAnswer() }
        switch answer {
        case .closes: return nil
        case .fails: throw AppleIDFailure()
        case .agrees(let name):
            return AppleProof(userID: "apple-user", identityToken: "token", authorizationCode: "code",
                              nonce: nonce, name: name)
        }
    }

    func state(of userID: String) async -> ASAuthorizationAppleIDProvider.CredentialState? { state }
}

/// The server, answering by path. Remembers what it was sent.
final class StubServer: URLProtocol {
    nonisolated(unsafe) static var answers: [String: (Int, String)] = [:]
    nonisolated(unsafe) static var asked: [String] = []
    nonisolated(unsafe) static var bodies: [String: [String: Any]] = [:]
    /// Every body in order, and with whose login: the app these tests run in may be
    /// logged in too, and says things for itself.
    nonisolated(unsafe) static var sent: [(login: String, name: String, body: [String: Any])] = []

    /// Everything asked with a login, with or without a body.
    nonisolated(unsafe) static var logins: [(login: String, name: String)] = []
    nonisolated(unsafe) static var isOffline = false
    /// Requests that iOS may answer with something old, without asking.
    nonisolated(unsafe) static var fromMemory: [String] = []

    static func start(_ answers: [String: (Int, String)]) {
        self.answers = answers
        (asked, bodies, sent, logins, isOffline, fromMemory) = ([], [:], [], [], false, [])
        URLProtocol.registerClass(StubServer.self)
    }

    static func asked(_ name: String, by token: String) -> Int {
        logins.count { $0.name == name && $0.login == "Bearer \(token)" }
    }

    nonisolated override class func canInit(with request: URLRequest) -> Bool { true }
    nonisolated override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    nonisolated override func startLoading() {
        let name = "\(request.httpMethod ?? "") \(request.url?.path() ?? "")"
        guard !Self.isOffline else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        Self.asked.append(name)
        if request.cachePolicy != .reloadIgnoringLocalCacheData { Self.fromMemory.append(name) }
        Self.logins.append((request.value(forHTTPHeaderField: "Authorization") ?? "", name))
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            Self.bodies[name] = try? JSONSerialization.jsonObject(with: stream) as? [String: Any]
            Self.sent.append((request.value(forHTTPHeaderField: "Authorization") ?? "", name, Self.bodies[name] ?? [:]))
        }
        let (status, body) = Self.answers[name] ?? (404, "{}")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    nonisolated override func stopLoading() {}
}

@MainActor
final class AppleSignInTests: XCTestCase {
    private var accounts: FakeAccounts!
    private var apple: FakeApple!
    private var restore: [() -> Void] = []

    private var noor: PersonNameComponents {
        var name = PersonNameComponents()
        (name.givenName, name.familyName) = ("Noor", "Ahmed")
        return name
    }

    /// Everything a sign-in writes on this phone is put back afterwards.
    override func setUp() async throws {
        accounts = FakeAccounts()
        apple = FakeApple()
        let (token, pending, user, name) = (SharedKeychain.token, SharedKeychain.pendingSignupToken,
                                            SharedKeychain.appleUserID, SharedKeychain.appleName)
        let group = AppGroup.defaults, saved = [SharedKeys.displayName, "authUsername", SharedKeys.leaderboard]
            .map { ($0, group.object(forKey: $0)) }
        let step = UserDefaults.standard.data(forKey: PendingAuth.key)
        let onboarded = UserDefaults.standard.object(forKey: "hasCompletedOnboarding")
        let accepted = UserDefaults.standard.object(forKey: PrivacyPolicy.acceptedKey)
        restore = [{
            SharedKeychain.token = token
            SharedKeychain.pendingSignupToken = pending
            SharedKeychain.appleUserID = user
            SharedKeychain.appleName = name
            for (key, value) in saved { group.set(value, forKey: key) }
            UserDefaults.standard.set(step, forKey: PendingAuth.key)
            UserDefaults.standard.set(onboarded, forKey: "hasCompletedOnboarding")
            UserDefaults.standard.set(accepted, forKey: PrivacyPolicy.acceptedKey)
        }]
        UserDefaults.standard.set(0, forKey: PrivacyPolicy.acceptedKey)
        PendingAuth.clear()
        SharedKeychain.token = nil
        SharedKeychain.appleUserID = nil
        SharedKeychain.appleName = nil
        UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")   // no permission prompts
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(StubServer.self)
        restore.forEach { $0() }
        TestAccounts.forget("u1", "u9")
    }

    private func flow() -> AppleFlow { AppleFlow(service: accounts, apple: apple) }

    // MARK: The tap

    func testSomeoneNewGoesToTheNameStepWithTheirName() async throws {
        apple.answer = .agrees(noor)
        accounts.newWithApple = ("new-token", "u9", "654321", "x@privaterelay.appleid.com")
        let flow = flow()
        flow.submit()
        await flow.finishWorking()
        XCTAssertNil(flow.problem)
        XCTAssertEqual(accounts.calls, ["nonce", "apple token nonce-1"])
        let account = try XCTUnwrap(flow.newAccount)
        XCTAssertEqual(account.step, .signupName)
        XCTAssertEqual(account.name, "Noor Ahmed")

        let signUp = SignUpFlow(service: accounts, resuming: account, token: SharedKeychain.pendingSignupToken)
        XCTAssertEqual(signUp.step, .name)
        XCTAssertEqual(signUp.name, "Noor Ahmed", "already filled in")
        signUp.finish()
        await signUp.finishWorking()
        XCTAssertEqual(accounts.calls.last,
                       "completeSignup new-token u9 Noor Ahmed photo:false apple x@privaterelay.appleid.com")
    }

    func testSomeoneReturningGoesStraightIn() async {
        let flow = flow()
        flow.submit()
        await flow.finishWorking()
        XCTAssertNil(flow.newAccount)
        XCTAssertNil(flow.problem)
        XCTAssertNil(PendingAuth.load(), "no step to come back to")
    }

    func testClosingApplesSheetSaysNothing() async {
        apple.answer = .closes
        let flow = flow()
        flow.submit()
        await flow.finishWorking()
        XCTAssertNil(flow.problem)
        XCTAssertFalse(flow.isWorking, "the button is ready again")
        XCTAssertFalse(accounts.calls.contains { $0.hasPrefix("apple") })
    }

    func testEveryOtherFailureIsExplained() async {
        let cases: [(Error, String)] = [
            (server(401, "Apple sign-in couldn't be verified. Please try again."), "didn't go through"),
            (server(404, "Not Found"), "use your email"),
            (server(409, "connected to a different Apple ID"), "different Apple ID"),
            (server(429, "Too many attempts"), "Wait a minute"),
            (server(503, "Couldn't reach Apple."), "couldn't reach Apple"),
            (server(500, "Internal Server Error"), "on our side"),
            (APIClient.APIError.offline, "offline"),
            (APIClient.APIError.unreachable, "couldn't reach SmartSalat"),
        ]
        for (error, words) in cases {
            accounts.errors["apple"] = [error]
            let flow = flow()
            flow.submit()
            await flow.finishWorking()
            XCTAssertEqual(flow.problem?.place, .form)
            XCTAssertTrue(flow.problem?.message.contains(words) == true, "\(flow.problem?.message ?? "nothing")")
        }
        apple.answer = .fails
        let flow = flow()
        flow.submit()
        await flow.finishWorking()
        XCTAssertTrue(flow.problem?.message.contains("signed in to Apple in Settings") == true)
    }

    func testADoubleTapOpensOneSheet() async {
        let flow = flow()
        flow.submit()
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(apple.asked.count, 1)
        XCTAssertEqual(accounts.calls.filter { $0.hasPrefix("apple") }.count, 1)
    }

    // MARK: The one-time number

    func testTheNumberIsFetchedAheadAndUsedOnce() async {
        let flow = flow()
        flow.prepare()
        flow.prepare()
        apple.answer = .closes
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(apple.asked, ["nonce-1"], "waited for the one on its way instead of asking twice")
        apple.answer = .agrees(nil)
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(apple.asked, ["nonce-1", "nonce-2"], "a new one for a new try")
    }

    func testFetchingAheadMayFailQuietly() async {
        accounts.errors["nonce"] = [APIClient.APIError.unreachable]
        let flow = flow()
        flow.prepare()
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertNil(flow.problem)
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(apple.asked, ["nonce-2"])
        // But a tap with no server says so, before Apple's sheet opens.
        accounts.errors["nonce"] = [APIClient.APIError.offline, APIClient.APIError.offline]
        let offline = AppleFlow(service: accounts, apple: apple)
        offline.submit()
        await offline.finishWorking()
        XCTAssertTrue(offline.problem?.message.contains("offline") == true)
        XCTAssertEqual(apple.asked.count, 1)
    }

    func testAppleGetsTheHashOfTheNumber() {
        XCTAssertEqual(AppleID.sha256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testLeavingThePageWhileTheServerWakesUpOpensNoSheet() async {
        accounts.isHeld = true
        let flow = flow()
        flow.submit()
        flow.cancel()
        accounts.isHeld = false
        try? await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(apple.asked, [])
        XCTAssertNil(flow.newAccount)
    }

    // MARK: The name

    func testTheNameIsKeptEvenIfTheServerFailsAndAppleNeverSaysItAgain() async {
        apple.answer = .agrees(noor)
        accounts.newWithApple = ("new-token", "u9", nil, nil)
        accounts.errors["apple"] = [APIClient.APIError.unreachable]
        let first = flow()
        first.submit()
        await first.finishWorking()
        XCTAssertNotNil(first.problem)
        // The app is closed and opened again; now Apple gives no name.
        apple.answer = .agrees(nil)
        let second = flow()
        second.submit()
        await second.finishWorking()
        XCTAssertEqual(second.newAccount?.name, "Noor Ahmed")
        XCTAssertEqual(PendingAuth.load(), second.newAccount, "and the step is saved for next time")
    }

    func testTheNameIsNeverGivenToSomeoneElse() {
        AppleName.save("Noor", for: "apple-user")
        XCTAssertEqual(AppleName.load(for: "apple-user"), "Noor")
        XCTAssertNil(AppleName.load(for: "another-user"))
    }

    func testNamesAreMadeToFitTheRule() {
        func suggestion(_ given: String?, _ family: String?) -> String? {
            var name = PersonNameComponents()
            (name.givenName, name.familyName) = (given, family)
            return DisplayName.suggestion(from: name)
        }
        XCTAssertEqual(suggestion("Noor", "Ahmed"), "Noor Ahmed")
        XCTAssertEqual(suggestion("Zoë", "O’Brien-Lee"), "Zoe OBrien Lee")
        XCTAssertEqual(suggestion("Тимур", nil), "Timur")
        XCTAssertEqual(suggestion("Muhammad Abdullah", "Al-Rahmani"), "Muhammad Abdullah", "too long together")
        XCTAssertEqual(suggestion("Abdurrahmanibnmuhammad", nil), "Abdurrahmanibnmuhamm")
        XCTAssertEqual(suggestion(nil, "Khan"), "Khan")
        for (given, family) in [("محمد", "أحمد"), ("🌙", nil), ("A", nil), (nil, nil)] as [(String?, String?)] {
            XCTAssertNil(suggestion(given, family), "\(given ?? "-"): they type one")
        }
        for name in ["Noor", "Zoë Ångström", "李 小龙", "Ayşe Yılmaz"] {
            XCTAssertTrue(suggestion(name, nil).map(DisplayName.isValid) ?? true, name)
        }
    }

    func testFinishingLaterForgetsTheAccountButNotTheName() async throws {
        apple.answer = .agrees(noor)
        accounts.newWithApple = ("new-token", "u9", nil, nil)
        let flow = flow()
        flow.submit()
        await flow.finishWorking()
        let signUp = SignUpFlow(service: accounts, resuming: try XCTUnwrap(flow.newAccount), token: "new-token")
        signUp.finishLater()
        XCTAssertEqual(accounts.calls.last, "discard new-token")
        XCTAssertNil(PendingAuth.load())
        XCTAssertEqual(AppleName.load(for: "apple-user"), "Noor Ahmed")
    }

    /// A step saved by the app before this one still opens.
    func testAnOlderSavedStepStillLoads() throws {
        let old = #"{"step":"signupName","email":"a@b.co","codeSentAt":700000000,"username":"u1"}"#
        let pending = try JSONDecoder().decode(PendingAuth.self, from: Data(old.utf8))
        let flow = SignUpFlow(service: accounts, resuming: pending, token: "t")
        XCTAssertFalse(flow.usesApple)
        XCTAssertEqual(flow.name, "")
    }

    // MARK: The signed-in account

    private func manager(_ answers: [String: (Int, String)]) -> AuthManager {
        StubServer.start(answers)
        return AuthManager(store: PrayerStore(), apple: apple)
    }

    private func me(hasPassword: Bool = false, usesApple: Bool = true, email: String = "null",
                    policy: String = "null") -> (Int, String) {
        (200, #"{"username":"u9","friendCode":"654321","avatar":null,"friendPrivacy":"full","email":\#(email),"#
            + #""emailVerified":\#(email != "null"),"displayName":"Noor","hasPassword":\#(hasPassword),"usesApple":\#(usesApple),"#
            + #""policyVersion":\#(policy)}"#)
    }

    private func login(hasPassword: Bool = false) -> (Int, String) {
        (200, #"{"token":"t9","username":"u9","friendCode":"654321","email":null,"emailVerified":false,"#
            + #""displayName":"Noor","needsDisplayName":false,"hasPassword":\#(hasPassword),"usesApple":true}"#)
    }

    private var proof: AppleProof {
        AppleProof(userID: "apple-user", identityToken: "token", authorizationCode: "code", nonce: "n", name: noor)
    }

    private func signedIn(hasPassword: Bool = false, _ more: [String: (Int, String)] = [:]) async throws -> AuthManager {
        let auth = manager(["POST /auth/apple": login(hasPassword: hasPassword), "GET /me": me(hasPassword: hasPassword),
                            "GET /records": (200, #"{"records":{}}"#), "POST /logout": (204, ""),
                            "POST /auth/apple/nonce": (200, #"{"nonce":"n1"}"#)].merging(more) { $1 })
        let new = try await auth.continueWithApple(proof)
        XCTAssertNil(new)
        XCTAssertTrue(auth.isSignedIn)
        return auth
    }

    func testLoggingInSendsOnlyTheProof() async throws {
        let auth = try await signedIn()
        XCTAssertEqual(Set(StubServer.bodies["POST /auth/apple"]?.keys.map { $0 } ?? []),
                       ["identityToken", "nonce", "authorizationCode", "tzOffset"],
                       "never a name, an email or a user ID")
        XCTAssertTrue(auth.isAppleOnly)
        XCTAssertFalse(auth.needsEmailSetup, "Apple gave no email, and none is needed")
        XCTAssertFalse(auth.needsDisplayName)
        XCTAssertEqual(SharedKeychain.appleUserID, "apple-user")
    }

    func testStoppingAppleInSettingsSignsOutCalmly() async throws {
        let auth = try await signedIn()
        for state in [.authorized, .notFound, nil] as [ASAuthorizationAppleIDProvider.CredentialState?] {
            apple.state = state
            await auth.checkAppleID()
            XCTAssertTrue(auth.isSignedIn, "no reason to sign out")
        }
        apple.state = .revoked
        await auth.checkAppleID()
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertTrue(auth.appleWasStopped, "and the welcome screen says why")
        XCTAssertNil(auth.errorMessage)
        XCTAssertNil(SharedKeychain.appleUserID)
        XCTAssertFalse(StubServer.asked.contains { $0.hasPrefix("DELETE") || $0.contains("delete") }, "nothing is deleted")
        // Coming back takes the message away.
        _ = try await auth.continueWithApple(proof)
        XCTAssertFalse(auth.appleWasStopped)
    }

    func testIOSSayingSoWhileTheAppIsOpen() async throws {
        let auth = try await signedIn()
        apple.state = .notFound
        await auth.checkAppleID(wasTold: true)
        XCTAssertFalse(auth.isSignedIn)
    }

    func testSomeoneWhoLoggedInByEmailIsLeftAlone() async throws {
        let auth = manager(["POST /auth/login": (200, #"{"token":"t","username":"u1","email":"a@b.co","emailVerified":true,"displayName":"A"}"#),
                            "GET /me": me(hasPassword: true, usesApple: true, email: #""a@b.co""#),
                            "GET /records": (200, #"{"records":{}}"#)])
        try await auth.signIn(identifier: "a@b.co", password: "x")
        apple.state = .revoked
        await auth.checkAppleID(wasTold: true)
        XCTAssertTrue(auth.isSignedIn)
        XCTAssertFalse(auth.isAppleOnly, "they have a password too")
    }

    func testDeletingAnAppleAccountAsksApple() async throws {
        let auth = try await signedIn(["POST /auth/apple/delete-account": (204, "")])
        apple.answer = .closes
        await auth.deleteAccount()
        XCTAssertTrue(auth.isSignedIn, "closing the sheet changes nothing")
        XCTAssertNil(auth.errorMessage)

        apple.answer = .fails
        await auth.deleteAccount()
        XCTAssertTrue(auth.isSignedIn)
        XCTAssertTrue(auth.errorMessage?.contains("Apple couldn't confirm it's you") == true)

        apple.answer = .agrees(nil)
        // Deleting also ends the link at Apple, and iOS may say so meanwhile.
        apple.state = .revoked
        await auth.deleteAccount()
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertFalse(auth.appleWasStopped)
        XCTAssertEqual(apple.asked.last, "n1 only confirming")
        XCTAssertTrue(StubServer.asked.contains("POST /auth/apple/delete-account"))
        XCTAssertFalse(StubServer.asked.contains("DELETE /account"))
        XCTAssertNil(SharedKeychain.appleUserID)
    }

    func testDeletingAnAccountWithAPasswordStaysAsItWas() async throws {
        let auth = try await signedIn(hasPassword: true, ["DELETE /account": (204, "")])
        await auth.deleteAccount()
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertEqual(apple.asked, [])
    }

    /// Today's server, before this change is deployed there.
    func testAServerThatDoesNotKnowAppleYet() async throws {
        let auth = manager(["POST /auth/login": (200, #"{"token":"t","username":"u1","email":"a@b.co","emailVerified":true,"displayName":"A"}"#),
                            "GET /me": (200, #"{"username":"u1","friendCode":"1","email":"a@b.co","emailVerified":true,"displayName":"A"}"#),
                            "GET /records": (200, #"{"records":{}}"#)])
        try await auth.signIn(identifier: "a@b.co", password: "x")
        XCTAssertTrue(auth.profileLoaded)
        XCTAssertTrue(auth.hasPassword)
        XCTAssertFalse(auth.usesApple)
        let flow = AppleFlow(service: auth, apple: apple)
        flow.submit()
        await flow.finishWorking()
        XCTAssertTrue(flow.problem?.message.contains("use your email") == true)
        XCTAssertEqual(apple.asked, [])
    }

    // MARK: The accepted privacy policy

    private let saysIt = "PUT /privacy/accepted"
    private var said: [[String: Any]] { StubServer.sent.filter { $0.login == "Bearer t9" && $0.name == saysIt }.map(\.body) }
    private var timesSaid: Int { said.count }
    private var saidVersion: Int? { said.last?["version"] as? Int }
    private func accept(_ version: Int) { UserDefaults.standard.set(version, forKey: PrivacyPolicy.acceptedKey) }

    func testVersion3SaysWhatFriendsSeeAndWhatIsSaved() {
        XCTAssertGreaterThanOrEqual(PrivacyPolicy.currentVersion, 3)
        XCTAssertTrue(PrivacyPolicy.sections.contains {
            $0.title == "Who Can See It"
                && $0.body.contains("which of the five daily prayers you marked, today and on past days, and they can nudge you.")
        })
        XCTAssertTrue(PrivacyPolicy.sections.contains {
            $0.title == "Information Collected Automatically"
                && $0.body.contains("\n• Privacy policy: which version of this policy you accepted.\n")
        })
    }

    func testLoggingInTellsTheServerWhatWasAccepted() async throws {
        accept(3)
        let auth = try await signedIn([saysIt: (200, #"{"policyVersion":3}"#)])
        XCTAssertEqual(timesSaid, 1)
        XCTAssertEqual(saidVersion, 3)
        XCTAssertEqual(said.last?.count, 1, "the version and nothing else")
        await auth.sendAcceptedPolicy()
        await auth.sendAcceptedPolicy()
        XCTAssertEqual(timesSaid, 1, "once is enough")
    }

    func testTheServerKnowsAlready() async throws {
        accept(3)
        _ = try await signedIn(["GET /me": me(policy: "3")])
        XCTAssertEqual(timesSaid, 0)
    }

    func testNothingWasAccepted() async throws {
        let auth = try await signedIn([saysIt: (200, "{}")])
        await auth.sendAcceptedPolicy()
        XCTAssertEqual(timesSaid, 0, "never says more than was agreed to")
    }

    func testAnOlderVersionAndThenTheNewOne() async throws {
        accept(2)
        let auth = try await signedIn([saysIt: (200, "{}")])
        XCTAssertEqual(saidVersion, 2, "exactly what was accepted, not the newest there is")
        accept(PrivacyPolicy.currentVersion)
        await auth.sendAcceptedPolicy()
        XCTAssertEqual(saidVersion, PrivacyPolicy.currentVersion)
        XCTAssertEqual(timesSaid, 2)
    }

    /// No connection, or a server from before this: the app goes on, and tries again.
    func testItIsTriedAgainQuietly() async throws {
        accept(3)
        let auth = try await signedIn()
        XCTAssertEqual(timesSaid, 1)
        XCTAssertTrue(auth.isSignedIn)
        XCTAssertNil(auth.errorMessage)
        StubServer.answers[saysIt] = (200, "{}")
        await auth.sendAcceptedPolicy()
        await auth.sendAcceptedPolicy()
        XCTAssertEqual(timesSaid, 2)
    }

    func testOneAtATime() async throws {
        let auth = try await signedIn([saysIt: (200, "{}")])
        accept(2)
        let first = Task { await auth.sendAcceptedPolicy() }
        let second = Task { await auth.sendAcceptedPolicy() }
        _ = await (first.value, second.value)
        XCTAssertEqual(timesSaid, 1, "opening the app asks twice, the server hears it once")

        accept(3)
        let third = Task { await auth.sendAcceptedPolicy() }
        await Task.yield()
        accept(4)   // agreed while 3 was on its way
        await auth.sendAcceptedPolicy()
        await third.value
        XCTAssertEqual(saidVersion, 4, "and the newest is never left out")
    }

    func testTheNextAccountOnThisPhoneSaysItToo() async throws {
        accept(3)
        let auth = try await signedIn([saysIt: (200, "{}")])
        auth.signOut()
        await auth.sendAcceptedPolicy()
        XCTAssertEqual(timesSaid, 1, "nobody is signed in")
        _ = try await auth.continueWithApple(proof)
        XCTAssertEqual(timesSaid, 2)
    }

    func testANewAccountSaysItAfterTheNameStep() async throws {
        accept(3)
        let auth = manager(["POST /display-name": (200, #"{"displayName":"Noor"}"#), "GET /records": (200, #"{"records":{}}"#),
                            saysIt: (200, "{}")])
        try await auth.completeSignup(token: "t9", username: "u9", friendCode: nil, email: nil,
                                      usesApple: true, displayName: "Noor", photo: nil)
        for _ in 0..<100 where timesSaid == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(saidVersion, 3)
    }
}
