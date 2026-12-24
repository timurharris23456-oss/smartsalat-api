//
//  AuthFlowTests.swift
//  salattrackerTests
//
//  The login and account flows, from the first tap to the last, with a stand-in
//  for the server. Nothing here goes online or touches the signed-in account.
//

import SwiftUI
import XCTest
@testable import salattracker

/// Answers the account requests, and remembers what was asked.
@MainActor
final class FakeAccounts: AccountService {
    private(set) var calls: [String] = []
    /// Errors to answer with, in order, by request name. After those it says yes.
    var errors: [String: [Error]] = [:]
    /// Holds every answer back until it is opened.
    var isHeld = false

    private func answer(_ name: String, _ detail: String = "") async throws {
        calls.append(detail.isEmpty ? name : "\(name) \(detail)")
        while isHeld { try await Task.sleep(for: .milliseconds(5)) }
        if var waiting = errors[name], !waiting.isEmpty {
            let error = waiting.removeFirst()
            errors[name] = waiting
            throw error
        }
    }

    func signIn(identifier: String, password: String) async throws { try await answer("signIn", identifier) }
    func signupStart(email: String, password: String) async throws { try await answer("signupStart", email) }
    func signupVerify(email: String, code: String)
        async throws -> (token: String, username: String, friendCode: String?, email: String?) {
        try await answer("signupVerify", code)
        return ("fake-token", "u123", "123456", email)
    }
    func completeSignup(token: String, username: String, friendCode: String?, email: String?,
                        usesApple: Bool, displayName: String, photo: Data?) async throws {
        try await answer("completeSignup", "\(token) \(username) \(displayName) photo:\(photo != nil)"
                         + (usesApple ? " apple \(email ?? "no email")" : ""))
    }
    /// The account Continue with Apple leads to if it still needs a name; nil goes straight in.
    var newWithApple: (token: String, username: String, friendCode: String?, email: String?)?
    func appleNonce() async throws -> String {
        try await answer("nonce")
        return "nonce-\(calls.filter { $0 == "nonce" }.count)"
    }
    func continueWithApple(_ proof: AppleProof)
        async throws -> (token: String, username: String, friendCode: String?, email: String?)? {
        try await answer("apple", "\(proof.identityToken) \(proof.nonce)")
        return newWithApple
    }
    func discardSignupSession(token: String) { calls.append("discard \(token)") }
    func resendSignupCode(email: String) async throws { try await answer("resend", email) }
    func forgotPassword(email: String) async throws { try await answer("forgot", email) }
    func resetPassword(email: String, code: String, newPassword: String) async throws {
        try await answer("reset", "\(email) \(code)")
    }
    func attachEmailStart(_ email: String) async throws { try await answer("attachStart", email) }
    func attachEmailVerify(code: String) async throws { try await answer("attachVerify", code) }
    func finishAccountSetup(email: String, displayName: String, photo: Data?) async throws {
        try await answer("finishSetup", "\(email) \(displayName)")
    }
    func updateDisplayName(_ name: String, photo: Data?) async throws { try await answer("name", name) }
    func changePassword(current: String, newPassword: String) async throws { try await answer("changePassword") }
}

/// Stops every request before it leaves the phone, with the error of our choice.
final class NoNetwork: URLProtocol {
    nonisolated(unsafe) static var code = URLError.notConnectedToInternet
    nonisolated override class func canInit(with request: URLRequest) -> Bool { true }
    nonisolated override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    nonisolated override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(Self.code)) }
    nonisolated override func stopLoading() {}
}

func server(_ status: Int, _ detail: String) -> APIClient.APIError { .server(detail, status: status) }

@MainActor
final class AuthFlowTests: XCTestCase {
    private var accounts: FakeAccounts!
    private var savedPending: Data?
    private var savedToken: String?

    override func setUp() async throws {
        accounts = FakeAccounts()
        savedPending = UserDefaults.standard.data(forKey: PendingAuth.key)
        savedToken = SharedKeychain.pendingSignupToken
        PendingAuth.clear()
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedPending, forKey: PendingAuth.key)
        SharedKeychain.pendingSignupToken = savedToken
    }

    // MARK: Log in

    func testLogInChecksTheFieldsBeforeAsking() {
        let flow = LogInFlow(service: accounts)
        flow.submit()
        XCTAssertEqual(flow.problem?.place, .email)
        flow.email = "a@b.co"
        XCTAssertNil(flow.problem, "typing takes the message away")
        flow.submit()
        XCTAssertEqual(flow.problem?.place, .password)
        XCTAssertEqual(accounts.calls, [])
    }

    func testDoubleTapAsksOnce() async {
        let flow = LogInFlow(service: accounts, email: " a@b.co ")
        flow.password = "whatever"
        accounts.isHeld = true
        flow.submit()
        flow.submit()
        XCTAssertTrue(flow.isWorking)
        accounts.isHeld = false
        await flow.finishWorking()
        XCTAssertFalse(flow.isWorking)
        XCTAssertEqual(accounts.calls, ["signIn a@b.co"])
    }

    func testWrongPasswordIsSaidUnderThePassword() async {
        accounts.errors["signIn"] = [server(401, "Wrong email or password")]
        let flow = LogInFlow(service: accounts, email: "a@b.co")
        flow.password = "nope"
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(flow.problem?.place, .password)
        XCTAssertEqual(flow.password, "nope", "nothing typed is lost")
    }

    /// The only way back in for an old account that never added an email.
    func testAnOldUsernameStillGoesThrough() async {
        let flow = LogInFlow(service: accounts, email: "oldtimer")
        flow.password = "secret6"
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(accounts.calls, ["signIn oldtimer"])
    }

    func testAnAnswerAfterGoingBackIsIgnored() async {
        accounts.errors["signIn"] = [server(401, "Wrong email or password")]
        accounts.isHeld = true
        let flow = LogInFlow(service: accounts, email: "a@b.co")
        flow.password = "nope"
        flow.submit()
        flow.cancel()
        accounts.isHeld = false
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertNil(flow.problem)
        XCTAssertFalse(flow.isWorking)
    }

    /// iOS offers to save what is in a password box as it goes away, so a password
    /// that was never used must be gone before the page is.
    func testBackingOutEmptiesThePasswordsFirst() async {
        let logIn = LogInFlow(service: accounts, email: "a@b.co")
        let signUp = SignUpFlow(service: accounts, email: "a@b.co")
        let reset = ResetFlow(service: accounts, email: "a@b.co")
        let change = ChangePasswordFlow(service: accounts)
        logIn.password = "never-used"; signUp.password = "never-used"; reset.password = "never-used"
        change.current = "old-one"; change.new = "never-used"; change.confirm = "never-used"

        for (flow, passwords) in [(logIn as AccountFlow, { logIn.password }), (signUp, { signUp.password }),
                                  (reset, { reset.password }),
                                  (change, { change.current + change.new + change.confirm })] {
            let left = expectation(description: "\(type(of: flow)) is left")
            var isStillThere = true
            flow.abandon { isStillThere = false; left.fulfill() }
            XCTAssertEqual(passwords(), "")
            XCTAssertTrue(isStillThere, "the empty box is drawn before the page goes")
            await fulfillment(of: [left], timeout: 1)
        }
        XCTAssertEqual(signUp.email, "a@b.co", "the email is still carried over")

        var left = false
        LogInFlow(service: accounts).abandon { left = true }
        XCTAssertTrue(left, "nothing typed, nothing to wait for")
    }

    // MARK: Sign up

    /// At the code step, with the code sent.
    private func signUpAtCode(email: String = "new@b.co") async -> SignUpFlow {
        let flow = SignUpFlow(service: accounts, email: email)
        flow.password = "longenough"
        flow.submitAccount()
        await flow.finishWorking()
        XCTAssertEqual(flow.step, .code)
        return flow
    }

    func testSignUpFromStartToFinish() async {
        let flow = await signUpAtCode(email: " New@B.co ")
        XCTAssertEqual(PendingAuth.load()?.step, .signupCode)

        flow.code = "12345"
        XCTAssertFalse(flow.isWorking)
        flow.code = "123456"   // the last digit submits
        XCTAssertTrue(flow.isWorking)
        await flow.finishWorking()
        XCTAssertEqual(flow.step, .name)
        XCTAssertEqual(PendingAuth.load()?.step, .signupName)

        flow.finish()
        XCTAssertEqual(flow.problem, .badName)
        flow.name = "  Yusuf   Ali "
        flow.photo = Data([1])
        flow.finish()
        await flow.finishWorking()
        XCTAssertNil(flow.problem)
        XCTAssertEqual(accounts.calls, ["signupStart new@b.co", "signupVerify 123456",
                                        "completeSignup fake-token u123 Yusuf Ali photo:true"])
    }

    func testSignUpShowsTheRealPasswordRule() {
        let flow = SignUpFlow(service: accounts, email: "a@b.co")
        flow.password = "1234567"
        flow.submitAccount()
        XCTAssertEqual(flow.problem, AuthProblem(.password, "At least 8 characters."))
        flow.email = "not an email"
        flow.submitAccount()
        XCTAssertEqual(flow.problem?.place, .email)
        XCTAssertEqual(accounts.calls, [])
    }

    func testEmailAlreadyUsedOffersLogIn() async {
        accounts.errors["signupStart"] = [server(409, "That email is already registered.")]
        let flow = SignUpFlow(service: accounts, email: "a@b.co")
        flow.password = "longenough"
        flow.submitAccount()
        await flow.finishWorking()
        XCTAssertEqual(flow.step, .account)
        XCTAssertEqual(flow.problem?.place, .email)
        XCTAssertEqual(flow.problem?.remedy, .logIn)
    }

    func testWrongCodeEmptiesTheBoxes() async {
        accounts.errors["signupVerify"] = [server(400, "Incorrect code.")]
        let flow = await signUpAtCode()
        flow.code = "000000"
        await flow.finishWorking()
        XCTAssertEqual(flow.step, .code)
        XCTAssertEqual(flow.code, "")
        XCTAssertEqual(flow.problem?.place, .code)
        flow.code = "1"
        XCTAssertNil(flow.problem)
    }

    func testGoingBackAndForthSendsOneCode() async {
        let flow = await signUpAtCode()
        flow.backToAccount()
        XCTAssertEqual(flow.step, .account)
        flow.submitAccount()
        XCTAssertEqual(flow.step, .code)
        XCTAssertEqual(accounts.calls, ["signupStart new@b.co"])

        flow.backToAccount()
        flow.email = "other@b.co"
        flow.submitAccount()
        await flow.finishWorking()
        XCTAssertEqual(accounts.calls, ["signupStart new@b.co", "signupStart other@b.co"])
    }

    func testResendAfterTheRequestExpiredStartsAgain() async {
        let flow = await signUpAtCode()
        accounts.errors["resend"] = [server(400, "Start over — that request expired.")]
        flow.resend()
        await flow.finishWorking()
        XCTAssertEqual(flow.step, .code)
        XCTAssertNil(flow.problem)
        XCTAssertEqual(accounts.calls, ["signupStart new@b.co", "resend new@b.co", "signupStart new@b.co"])
    }

    /// After a restart the password is gone, so it has to be asked for.
    func testResendAfterARestartGoesBackToTheFirstStep() async {
        let pending = PendingAuth(step: .signupCode, email: "new@b.co", codeSentAt: Date())
        let flow = SignUpFlow(service: accounts, resuming: pending)
        XCTAssertEqual(flow.step, .code)
        accounts.errors["resend"] = [server(400, "Start over — that request expired.")]
        flow.resend()
        await flow.finishWorking()
        XCTAssertEqual(flow.step, .account)
        XCTAssertEqual(flow.email, "new@b.co")
        XCTAssertNotNil(flow.problem)
    }

    // MARK: Coming back to the same step

    func testComesBackToTheNameStep() async {
        let first = await signUpAtCode()
        first.code = "123456"
        await first.finishWorking()

        let again = SignUpFlow(service: accounts, resuming: PendingAuth.load(),
                               token: SharedKeychain.pendingSignupToken)
        XCTAssertEqual(again.step, .name)
        again.name = "Yusuf"
        again.finish()
        await again.finishWorking()
        XCTAssertEqual(accounts.calls.last, "completeSignup fake-token u123 Yusuf photo:false")
    }

    func testFinishLaterForgetsEverything() async {
        let flow = await signUpAtCode()
        flow.code = "123456"
        await flow.finishWorking()
        flow.finishLater()
        XCTAssertNil(PendingAuth.load())
        XCTAssertNil(SharedKeychain.pendingSignupToken)
        XCTAssertEqual(accounts.calls.last, "discard fake-token")
    }

    func testAnOldCodeStepIsNotResumed() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "AuthFlowTests"))
        defer { store.removePersistentDomain(forName: "AuthFlowTests") }
        let now = Date()
        PendingAuth(step: .signupCode, email: "a@b.co", codeSentAt: now).save(in: store)
        XCTAssertNotNil(PendingAuth.load(from: store, now: now + 50 * 60))
        XCTAssertNil(PendingAuth.load(from: store, now: now + 61 * 60))
        XCTAssertNil(store.data(forKey: PendingAuth.key), "and it is cleaned up")

        // The account exists by the name step, so that one keeps.
        PendingAuth(step: .signupName, email: "a@b.co", codeSentAt: now, username: "u1").save(in: store)
        XCTAssertNotNil(PendingAuth.load(from: store, now: now + 3 * 24 * 60 * 60))
    }

    func testNothingSecretIsSavedInTheOpen() async throws {
        let flow = await signUpAtCode()
        flow.code = "123456"
        await flow.finishWorking()
        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: PendingAuth.key))
        let saved = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(saved.contains("longenough"))
        XCTAssertFalse(saved.contains("fake-token"))
    }

    // MARK: Forgot password

    func testResetFromStartToFinish() async {
        let flow = ResetFlow(service: accounts, email: "A@B.co")
        flow.sendCode()
        await flow.finishWorking()
        XCTAssertEqual(flow.step, .code)

        flow.code = "123456"   // no password yet: go there instead of submitting
        XCTAssertFalse(flow.isWorking)
        XCTAssertEqual(flow.wantsPassword, 1)
        flow.password = "short"
        flow.submit()
        XCTAssertEqual(flow.problem?.place, .newPassword)
        flow.password = "longenough"
        accounts.errors["reset"] = [server(400, "Incorrect code.")]
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(flow.code, "")
        XCTAssertFalse(flow.isDone)

        flow.code = "654321"   // the password is there now, so this submits
        await flow.finishWorking()
        XCTAssertTrue(flow.isDone)
        XCTAssertNil(PendingAuth.load())
        XCTAssertEqual(accounts.calls, ["forgot a@b.co", "reset a@b.co 123456", "reset a@b.co 654321"])
    }

    func testResetDoesNotCarryOverAUsername() {
        XCTAssertEqual(ResetFlow(service: accounts, email: "oldtimer").email, "")
        XCTAssertEqual(ResetFlow(service: accounts, email: "a@b.co").email, "a@b.co")
    }

    // MARK: The other account screens

    func testAnOldAccountAddsItsEmail() async {
        accounts.errors["attachStart"] = [server(409, "That email is already registered.")]
        let flow = EmailSetupFlow(service: accounts)
        flow.email = "taken@b.co"
        flow.sendCode()
        await flow.finishWorking()
        XCTAssertEqual(flow.problem?.place, .email)
        XCTAssertNil(flow.problem?.remedy, "already signed in, so logging in is no help")

        flow.email = "mine@b.co"
        flow.sendCode()
        await flow.finishWorking()
        XCTAssertEqual(PendingAuth.load()?.step, .setupCode)
        XCTAssertEqual(EmailSetupFlow(service: accounts, resuming: PendingAuth.load()).step, .code)
        flow.code = "123456"
        await flow.finishWorking()
        flow.name = "Old Timer"
        flow.finish()
        await flow.finishWorking()
        XCTAssertEqual(accounts.calls, ["attachStart taken@b.co", "attachStart mine@b.co",
                                        "attachVerify 123456", "finishSetup mine@b.co Old Timer"])
    }

    func testChangingThePassword() async {
        let flow = ChangePasswordFlow(service: accounts)
        flow.current = "old"
        flow.new = "longenough"
        flow.confirm = "longenougH"
        flow.submit()
        XCTAssertEqual(flow.problem, .mismatch)
        flow.confirm = "longenough"
        accounts.errors["changePassword"] = [server(401, "Current password is incorrect.")]
        flow.submit()
        await flow.finishWorking()
        XCTAssertEqual(flow.problem?.place, .password)
        flow.submit()
        await flow.finishWorking()
        XCTAssertTrue(flow.isDone)
    }

    func testChangingTheName() async {
        let flow = NameFlow(service: accounts, name: "Yusuf")
        flow.name = "Yusuf!"
        flow.submit()
        XCTAssertEqual(flow.problem, .badName)
        flow.name = "Yusuf A"
        flow.submit()
        await flow.finishWorking()
        XCTAssertTrue(flow.isDone)
        XCTAssertEqual(accounts.calls, ["name Yusuf A"])
    }

    // MARK: Messages

    func testEveryServerAnswerLandsInTheRightPlace() {
        let cases: [(AuthProblem.Request, Error, AuthProblem.Place, String)] = [
            (.logIn, server(401, "Wrong email or password"), .password, "don't match"),
            (.logIn, server(429, "Too many attempts."), .form, "Wait a minute"),
            (.sendCode, server(409, "That email is already registered."), .email, "already has an account"),
            (.sendCode, server(400, "Enter a valid email address."), .email, "doesn't look like"),
            (.sendCode, server(503, "Couldn't send the email."), .form, "couldn't send"),
            (.checkCode, server(400, "Incorrect code."), .code, "not the right code"),
            (.checkCode, server(400, "That code has expired. Request a new one."), .code, "expired"),
            (.checkCode, server(429, "Too many attempts — request a new code."), .code, "Ask for a new one"),
            (.resetPassword, server(400, "Incorrect code."), .code, "not the right code"),
            (.resetPassword, server(400, "Password must be at least 8 characters."), .newPassword, "At least 8"),
            (.changePassword, server(401, "Current password is incorrect."), .password, "not your current"),
            (.saveName, server(400, "Display name must be 2–20 letters."), .name, "2–20 letters"),
            (.logIn, APIClient.APIError.offline, .form, "You're offline"),
            (.logIn, APIClient.APIError.unreachable, .form, "couldn't reach"),
            (.logIn, server(500, "Traceback"), .form, "on our side"),
        ]
        for (request, error, place, words) in cases {
            let problem = AuthProblem(error, during: request)
            XCTAssertEqual(problem.place, place, "\(request) \(error)")
            XCTAssertTrue(problem.message.contains(words), problem.message)
        }
    }

    /// The whole way, from the network's own error to the words on the screen.
    func testNoInternetIsToldApartFromAServerThatIsDown() async {
        URLProtocol.registerClass(NoNetwork.self)
        defer { URLProtocol.unregisterClass(NoNetwork.self) }
        for (code, words) in [(URLError.notConnectedToInternet, "You're offline"),
                              (.dataNotAllowed, "You're offline"),
                              (.timedOut, "couldn't reach"), (.cannotConnectToHost, "couldn't reach")] {
            NoNetwork.code = code
            do {
                try await APIClient().forgotPassword(email: "a@b.co")
                XCTFail("nothing can have answered")
            } catch {
                let problem = AuthProblem(error, during: .sendCode)
                XCTAssertEqual(problem.place, .form)
                XCTAssertTrue(problem.message.contains(words), "\(code): \(problem.message)")
            }
        }
    }

    // MARK: The code and the countdown

    func testCodesArriveInEveryShape() {
        XCTAssertEqual(OneTimeCode.digits(in: "123456", over: ""), "123456")
        XCTAssertEqual(OneTimeCode.digits(in: "Your code is 123-456.", over: ""), "123456")
        XCTAssertEqual(OneTimeCode.digits(in: "12 34", over: "123"), "1234")
        XCTAssertEqual(OneTimeCode.digits(in: "12987654", over: "12"), "987654", "a paste onto a half-typed code")
        XCTAssertEqual(OneTimeCode.digits(in: "١٢٣٤٥٦", over: ""), "123456")
        XCTAssertEqual(OneTimeCode.digits(in: "1234567", over: "123456"), "7", "typing on after six starts again")
        XCTAssertEqual(OneTimeCode.digits(in: "no digits", over: ""), "")
    }

    /// A key pressed while a filled password is being drawn again still counts.
    func testRedrawingAPasswordLosesNothing() {
        XCTAssertEqual(PasswordRedraw.text("secret-pas", after: ""), "secret-pas")
        XCTAssertEqual(PasswordRedraw.text("secret-pas", after: "secret-pass"), "secret-pass")
        XCTAssertEqual(PasswordRedraw.text("secret-pas", after: "s"), "secret-pass")
        XCTAssertEqual(PasswordRedraw.text("secret-pas", after: "secret-pa"), "secret-pa")
    }

    func testResendCountdown() {
        let sent = Date()
        XCTAssertEqual(AuthResend.secondsLeft(sentAt: sent, now: sent), 60)
        XCTAssertEqual(AuthResend.secondsLeft(sentAt: sent, now: sent + 18.5), 42)
        XCTAssertEqual(AuthResend.secondsLeft(sentAt: sent, now: sent + 60), 0)
        XCTAssertEqual(AuthResend.secondsLeft(sentAt: sent, now: sent + 900), 0)
        XCTAssertEqual(AuthResend.secondsLeft(sentAt: sent, now: sent - 900), 60, "the clock was changed")
    }

    func testEmailCheck() {
        for good in ["a@b.co", " Name@Mail.Example.com "] { XCTAssertTrue(EmailAddress.isValid(good), good) }
        for bad in ["", "name", "a@b", "a b@c.co", "a@b .co"] { XCTAssertFalse(EmailAddress.isValid(bad), bad) }
    }

    // MARK: How it looks

    /// The logo in the app is the App Store icon, not a lookalike.
    func testLogoIsTheAppIcon() throws {
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let primary = try XCTUnwrap(icons["CFBundlePrimaryIcon"] as? [String: Any])
        let name = try XCTUnwrap((primary["CFBundleIconFiles"] as? [String])?.last)
        let icon = try pixels(XCTUnwrap(UIImage(named: name)), side: 60)
        let logo = try pixels(XCTUnwrap(UIImage(named: "LogoCard")), side: 60)
        let difference = zip(icon, logo).map { abs(Double($0) - Double($1)) }.reduce(0, +) / Double(icon.count)
        XCTAssertLessThan(difference, 4)
    }

    /// Everything written on the dawn sky stays readable, top to bottom, at every step.
    func testTextIsReadableOnTheSky() throws {
        for dawn in [0.22, 0.70, 0.90] as [CGFloat] {
            let sky = try pixels(picture(of: AuthSky(dawn: dawn)), side: 100)
            XCTAssertGreaterThan(sky[(68 * 100 + 50) * 4], 70, "the horizon's glow was drawn")
            for (name, color) in [("text", AuthTone.subtle), ("link", AuthTone.link), ("error", AuthTone.error)] {
                var worst = (ratio: 21.0, x: 0, y: 0)
                for y in 5..<100 {
                    for x in stride(from: 8, to: 95, by: 12) {   // where the text can be
                        let start = (y * 100 + x) * 4
                        let ratio = contrast(color, on: sky[start..<start + 3].map { Double($0) / 255 })
                        if ratio < worst.ratio { worst = (ratio, x, y) }
                    }
                }
                XCTAssertGreaterThan(worst.ratio, 4.5, "\(name) at \(worst) with dawn \(dawn)")
            }
        }
    }

    /// Drawn in a window, because the moving clouds are left out of still renders.
    private func picture(of view: some View) throws -> UIImage {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        RunLoop.current.run(until: Date() + 0.3)
        return UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func pixels(_ image: UIImage, side: Int) throws -> [UInt8] {
        var data = [UInt8](repeating: 0, count: side * side * 4)
        let context = try XCTUnwrap(CGContext(
            data: &data, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .high
        context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: side, height: side))
        return data
    }

    private func contrast(_ color: Color, on back: [Double]) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        let front = zip([r, g, b], back).map { Double($0) * Double(a) + $1 * (1 - Double(a)) }
        func luminance(_ c: [Double]) -> Double {
            let l = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        let (one, two) = (luminance(front), luminance(back))
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }
}
