//
//  AccountFlows.swift
//  salattracker
//
//  What each account screen is doing: the text typed so far, the step it is on,
//  the request that is running and the problem to show. The screens only draw
//  this, so whole flows can be tested without them.
//

import Combine
import Foundation

/// The account requests the flows need. AuthManager answers them in the app.
@MainActor
protocol AccountService: AnyObject {
    func signIn(identifier: String, password: String) async throws
    func signupStart(email: String, password: String) async throws
    func signupVerify(email: String, code: String)
        async throws -> (token: String, username: String, friendCode: String?, email: String?)
    func completeSignup(token: String, username: String, friendCode: String?, email: String?,
                        usesApple: Bool, displayName: String, photo: Data?) async throws
    func discardSignupSession(token: String)
    func appleNonce() async throws -> String
    func continueWithApple(_ proof: AppleProof)
        async throws -> (token: String, username: String, friendCode: String?, email: String?)?
    func resendSignupCode(email: String) async throws
    func forgotPassword(email: String) async throws
    func resetPassword(email: String, code: String, newPassword: String) async throws
    func attachEmailStart(_ email: String) async throws
    func attachEmailVerify(code: String) async throws
    func finishAccountSetup(email: String, displayName: String, photo: Data?) async throws
    func updateDisplayName(_ name: String, photo: Data?) async throws
    func changePassword(current: String, newPassword: String) async throws
}

extension AuthManager: AccountService {}

/// One request at a time: while one is running, another tap does nothing.
@MainActor
class AccountFlow: ObservableObject {
    @Published private(set) var isWorking = false
    @Published var problem: AuthProblem?

    let service: AccountService
    private var running: (id: UUID, task: Task<Void, Never>)?

    init(service: AccountService) { self.service = service }

    func run(_ request: AuthProblem.Request, _ action: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        problem = nil
        let id = UUID()
        let task = Task {
            var failure: AuthProblem?
            do { try await action() } catch { failure = AuthProblem(error, during: request) }
            guard running?.id == id else { return }   // cancelled in the meantime
            running = nil
            isWorking = false
            if let failure { fail(failure) }
        }
        running = (id, task)
    }

    /// Show a problem. Flows override this to act on some of them.
    func fail(_ problem: AuthProblem) { self.problem = problem }

    /// Typing takes the old message away.
    fileprivate func edited(_ changed: Bool) { if changed { problem = nil } }

    /// The same for a code; true once its last digit is in, so it submits itself.
    fileprivate func typed(_ code: String, over old: String) -> Bool {
        edited(code != old)
        return code != old && code.count == OneTimeCode.length
    }

    /// Stop waiting for the server, for someone who goes back.
    func cancel() {
        running?.task.cancel()
        running = nil
        isWorking = false
        problem = nil
    }

    /// Someone leaves without finishing. The password boxes are emptied before the
    /// page goes: iOS offers to save whatever is in them as they disappear, and one
    /// that was never used could take the place of the right one.
    func abandon(_ leave: @escaping () -> Void) {
        cancel()
        guard hasPassword else { return leave() }
        forgetPasswords()
        Task {
            try? await Task.sleep(for: .seconds(0.05))   // until the boxes are redrawn
            leave()
        }
    }

    /// Something is in a password box.
    var hasPassword: Bool { false }
    fileprivate func forgetPasswords() {}

    /// For tests: until the running request has been dealt with.
    func finishWorking() async { await running?.task.value }
}

// MARK: - Log in

@MainActor
final class LogInFlow: AccountFlow {
    @Published var email: String { didSet { edited(email != oldValue) } }
    @Published var password = "" { didSet { edited(password != oldValue) } }

    init(service: AccountService, email: String = "") {
        self.email = email
        super.init(service: service)
    }

    /// The email isn't checked for an "@": an old account that never added one can
    /// still be let in by typing its username here.
    func submit() {
        let identifier = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else { return problem = .noEmail }
        guard !password.isEmpty else { return problem = .noPassword }
        run(.logIn) { [self] in
            try await service.signIn(identifier: identifier, password: password)
        }
    }

    override var hasPassword: Bool { !password.isEmpty }
    override fileprivate func forgetPasswords() { password = "" }
}

// MARK: - Continue with Apple

@MainActor
final class AppleFlow: AccountFlow {
    /// Someone new: their account is there, and the name step comes next.
    @Published private(set) var newAccount: PendingAuth?

    private let apple: AppleIDProviding
    /// The server's one-time number, fetched ahead so Apple's sheet opens at once.
    /// The server takes it back for 15 minutes; after 10 a new one is safer.
    private var ready: (nonce: String, at: Date)?
    private var fetching: Task<Void, Never>?
    private static let nonceLasts: TimeInterval = 10 * 60

    init(service: AccountService, apple: AppleIDProviding) {
        self.apple = apple
        super.init(service: service)
    }

    /// The page with the button is there. If this fails, the tap tries again.
    func prepare() {
        guard fetching == nil, !isReady(at: Date()) else { return }
        fetching = Task {
            if let nonce = try? await service.appleNonce() { ready = (nonce, Date()) }
            fetching = nil
        }
    }

    private func isReady(at now: Date) -> Bool {
        ready.map { abs(now.timeIntervalSince($0.at)) < Self.nonceLasts } ?? false
    }

    private func takeNonce() async throws -> String {
        await fetching?.value
        defer { ready = nil }   // each is good for one try
        if let ready, isReady(at: Date()) { return ready.nonce }
        return try await service.appleNonce()
    }

    func submit() {
        run(.apple) { [self] in
            let nonce = try await takeNonce()
            try Task.checkCancellation()   // they left the page while the server woke up
            // Closed: back to the page, as if nothing happened.
            guard let proof = try await apple.ask(nonce: nonce, wantsNameAndEmail: true) else {
                return prepare()
            }
            // Before anything else can go wrong: Apple won't say it again.
            if let name = proof.name.flatMap(DisplayName.suggestion) { AppleName.save(name, for: proof.userID) }
            guard let new = try await service.continueWithApple(proof) else { return }
            try Task.checkCancellation()
            SharedKeychain.pendingSignupToken = new.token
            let account = PendingAuth(step: .signupName, email: new.email ?? "", codeSentAt: Date(),
                                      username: new.username, friendCode: new.friendCode,
                                      usesApple: true, name: AppleName.load(for: proof.userID))
            account.save()
            newAccount = account
        }
    }

    override func fail(_ problem: AuthProblem) {
        super.fail(problem)
        prepare()   // for another try
    }
}

// MARK: - Sign up

@MainActor
final class SignUpFlow: AccountFlow {
    enum Step: Int { case account = 1, code, name }

    @Published private(set) var step: Step = .account
    @Published var email: String { didSet { edited(email != oldValue) } }
    @Published var password = "" { didSet { edited(password != oldValue) } }
    @Published var code = "" { didSet { if typed(code, over: oldValue) { submitCode() } } }
    @Published var name = "" { didSet { edited(name != oldValue) } }
    @Published var photo: Data?
    @Published private(set) var codeSentAt = Date()

    /// What the last code was asked for with, so going back and forth without
    /// changing anything doesn't ask for another.
    private var asked: (email: String, password: String)?
    /// The new account, until the name step signs it in.
    private var session: (token: String, username: String, friendCode: String?, email: String?)?
    /// Made with Apple: only the name step is left.
    let usesApple: Bool

    private var address: String { EmailAddress.normalized(email) }

    init(service: AccountService, email: String = "", resuming pending: PendingAuth? = nil,
         token: String? = nil) {
        self.email = pending?.email ?? email
        usesApple = pending?.usesApple ?? false
        super.init(service: service)
        guard let pending else { return }
        codeSentAt = pending.codeSentAt
        switch pending.step {
        case .signupCode:
            step = .code
        case .signupName:
            guard let token, let username = pending.username else { return }
            session = (token, username, pending.friendCode, pending.email.isEmpty ? nil : pending.email)
            name = pending.name ?? ""
            step = .name
        default: break
        }
    }

    override var hasPassword: Bool { !password.isEmpty }
    override fileprivate func forgetPasswords() { password = "" }

    func submitAccount() {
        if let problem = AuthProblem.email(email) ?? .newPassword(password, at: .password) {
            return self.problem = problem
        }
        if let asked, asked == (address, password), Date().timeIntervalSince(codeSentAt) < 9 * 60 {
            problem = nil
            return step = .code
        }
        run(.sendCode) { [self] in
            try await service.signupStart(email: address, password: password)
            try Task.checkCancellation()
            codeSent()
            code = ""
            step = .code
        }
    }

    private func codeSent() {
        asked = (address, password)
        codeSentAt = Date()
        PendingAuth(step: .signupCode, email: address, codeSentAt: codeSentAt).save()
    }

    func submitCode() {
        guard code.count == OneTimeCode.length else { return problem = .shortCode }
        run(.checkCode) { [self] in
            let new = try await service.signupVerify(email: address, code: code)
            session = new
            // Saved at once: the account exists now, and the code can't be used again.
            SharedKeychain.pendingSignupToken = new.token
            PendingAuth(step: .signupName, email: new.email ?? address, codeSentAt: codeSentAt,
                        username: new.username, friendCode: new.friendCode).save()
            step = .name
        }
    }

    func resend() {
        run(.sendCode) { [self] in
            do {
                try await service.resendSignupCode(email: address)
            } catch APIClient.APIError.server(_, status: 400) where Password.isValid(password) {
                // The old request has expired; with the password still here, just ask anew.
                try await service.signupStart(email: address, password: password)
            }
            code = ""
            codeSent()
        }
    }

    override func fail(_ problem: AuthProblem) {
        if problem.remedy == .startOver { backToAccount() }
        if problem.place == .code { code = "" }   // ready for another try
        super.fail(problem)
    }

    func backToAccount() {
        cancel()
        code = ""
        step = .account
        PendingAuth.clear()
    }

    func finish() {
        guard DisplayName.isValid(name) else { return problem = .badName }
        guard let session else { return }
        run(.saveName) { [self] in
            try await service.completeSignup(token: session.token, username: session.username,
                                             friendCode: session.friendCode, email: session.email,
                                             usesApple: usesApple,
                                             displayName: DisplayName.normalized(name), photo: photo)
        }
    }

    /// Leave at the last step. The account is there; logging in asks for the name.
    func finishLater() {
        cancel()
        if let session { service.discardSignupSession(token: session.token) }
        session = nil
        PendingAuth.clear()
    }
}

// MARK: - Forgot password

@MainActor
final class ResetFlow: AccountFlow {
    enum Step { case email, code }

    @Published private(set) var step: Step = .email
    @Published var email: String { didSet { edited(email != oldValue) } }
    @Published var code = "" { didSet { if typed(code, over: oldValue) { codeIsIn() } } }
    @Published var password = "" { didSet { edited(password != oldValue) } }
    @Published private(set) var codeSentAt = Date()
    /// Goes up when the code is complete but the new password is still to come.
    @Published private(set) var wantsPassword = 0
    @Published private(set) var isDone = false

    var address: String { EmailAddress.normalized(email) }

    init(service: AccountService, email: String = "", resuming pending: PendingAuth? = nil) {
        // Only an email is useful here, not an old username typed on the last screen.
        self.email = pending?.email ?? (EmailAddress.isValid(email) ? email : "")
        super.init(service: service)
        if let pending {
            codeSentAt = pending.codeSentAt
            step = .code
        }
    }

    func sendCode() {
        if let problem = AuthProblem.email(email) { return self.problem = problem }
        run(.sendCode) { [self] in
            // Also for a new code: "resend" says yes without sending once one has expired.
            try await service.forgotPassword(email: address)
            try Task.checkCancellation()
            codeSentAt = Date()
            code = ""
            PendingAuth(step: .resetCode, email: address, codeSentAt: codeSentAt).save()
            step = .code
        }
    }

    private func codeIsIn() {
        if Password.isValid(password) { submit() } else { wantsPassword += 1 }
    }

    func submit() {
        guard code.count == OneTimeCode.length else { return problem = .shortCode }
        if let problem = AuthProblem.newPassword(password, at: .newPassword) { return self.problem = problem }
        run(.resetPassword) { [self] in
            try await service.resetPassword(email: address, code: code, newPassword: password)
            PendingAuth.clear()
            isDone = true
        }
    }

    override func fail(_ problem: AuthProblem) {
        if problem.place == .code { code = "" }
        super.fail(problem)
    }

    func backToEmail() {
        PendingAuth.clear()
        abandon { [self] in
            code = ""
            step = .email
        }
    }

    override var hasPassword: Bool { !password.isEmpty }
    override fileprivate func forgetPasswords() { password = "" }
}

// MARK: - An older account adding its email

@MainActor
final class EmailSetupFlow: AccountFlow {
    enum Step: Int { case email = 1, code, name }

    @Published private(set) var step: Step = .email
    @Published var email = "" { didSet { edited(email != oldValue) } }
    @Published var code = "" { didSet { if typed(code, over: oldValue) { submitCode() } } }
    @Published var name = "" { didSet { edited(name != oldValue) } }
    @Published var photo: Data?
    @Published private(set) var codeSentAt = Date()

    private var asked: String?
    private var address: String { EmailAddress.normalized(email) }

    init(service: AccountService, resuming pending: PendingAuth? = nil) {
        super.init(service: service)
        guard let pending, pending.step == .setupCode else { return }
        email = pending.email
        asked = pending.email
        codeSentAt = pending.codeSentAt
        step = .code
    }

    func sendCode() {
        if let problem = AuthProblem.email(email) { return self.problem = problem }
        if step == .email, asked == address, Date().timeIntervalSince(codeSentAt) < 9 * 60 {
            problem = nil
            return step = .code
        }
        run(.sendCode) { [self] in
            try await service.attachEmailStart(address)
            try Task.checkCancellation()
            asked = address
            codeSentAt = Date()
            code = ""
            PendingAuth(step: .setupCode, email: address, codeSentAt: codeSentAt).save()
            step = .code
        }
    }

    func submitCode() {
        guard code.count == OneTimeCode.length else { return problem = .shortCode }
        run(.checkCode) { [self] in
            try await service.attachEmailVerify(code: code)
            PendingAuth.clear()
            step = .name
        }
    }

    /// Already signed in here, so "log in instead" is no help.
    override func fail(_ problem: AuthProblem) {
        if problem.place == .code { code = "" }
        super.fail(problem.remedy == .logIn && problem.place != .form
                   ? AuthProblem(problem.place, "That email belongs to another account. Use a different one.")
                   : problem)
    }

    func backToEmail() {
        cancel()
        code = ""
        step = .email
        PendingAuth.clear()
    }

    func finish() {
        guard DisplayName.isValid(name) else { return problem = .badName }
        run(.saveName) { [self] in
            try await service.finishAccountSetup(email: address,
                                                 displayName: DisplayName.normalized(name), photo: photo)
        }
    }
}

// MARK: - Name only: a verified account without one, and Settings

@MainActor
final class NameFlow: AccountFlow {
    @Published var name: String { didSet { edited(name != oldValue) } }
    @Published var photo: Data?
    @Published private(set) var isDone = false

    init(service: AccountService, name: String = "") {
        self.name = name
        super.init(service: service)
    }

    func submit() {
        guard DisplayName.isValid(name) else { return problem = .badName }
        run(.saveName) { [self] in
            try await service.updateDisplayName(DisplayName.normalized(name), photo: photo)
            isDone = true
        }
    }
}

// MARK: - Change password (Settings)

@MainActor
final class ChangePasswordFlow: AccountFlow {
    @Published var current = "" { didSet { edited(current != oldValue) } }
    @Published var new = "" { didSet { edited(new != oldValue) } }
    @Published var confirm = "" { didSet { edited(confirm != oldValue) } }
    @Published private(set) var isDone = false

    func submit() {
        guard !current.isEmpty else { return problem = .noPassword }
        if let problem = AuthProblem.newPassword(new, at: .newPassword) { return self.problem = problem }
        guard new == confirm else { return problem = .mismatch }
        run(.changePassword) { [self] in
            try await service.changePassword(current: current, newPassword: new)
            isDone = true
        }
    }

    override var hasPassword: Bool { !(current + new + confirm).isEmpty }
    override fileprivate func forgetPasswords() { (current, new, confirm) = ("", "", "") }
}
