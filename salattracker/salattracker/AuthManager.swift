//
//  AuthManager.swift
//  salattracker
//
//  Owns the signed-in session and drives the PrayerStore's account sync.
//

import AuthenticationServices
import Foundation
import Combine
import UIKit

@MainActor
final class AuthManager: ObservableObject {
    /// The account's hidden internal id. Never shown in the UI — `displayName`
    /// is what the user and their friends see.
    @Published private(set) var username: String?
    @Published private(set) var displayName: String?
    @Published private(set) var email: String?
    @Published private(set) var emailVerified = false
    @Published private(set) var friendCode: String?
    @Published private(set) var avatarData: Data?
    /// The user's own friend-privacy mode as the server has it: "full",
    /// "streak_only", or nil if never chosen (prompt them to pick).
    @Published private(set) var friendPrivacy: String?
    /// What friends see now, chosen or not. Nil while nothing is known about it.
    @Published private(set) var friendsSee: String?
    /// A new account that hasn't chosen yet (`OpenPrivacyChoice`).
    @Published private(set) var isChoiceOpen = false
    /// True once /me has returned, so callers can tell "not loaded yet" from
    /// "loaded and unset".
    @Published private(set) var profileLoaded = false
    /// My profile is on the screen as it was last saved, until the server answers.
    @Published private(set) var showsSavedProfile = false
    /// How this account can log in: with a password, with Apple, or both.
    @Published private(set) var hasPassword = true
    @Published private(set) var usesApple = false
    /// Signed out because they stopped using their Apple ID with SmartSalat.
    @Published private(set) var appleWasStopped = false
    @Published var errorMessage: String?
    @Published var isWorking = false

    var isSignedIn: Bool { token != nil }

    /// Made with Apple: no password to change or to be asked for.
    var isAppleOnly: Bool { usesApple && !hasPassword }

    /// An older (username-only) account that hasn't attached a verified email —
    /// prompt them once to add + verify one (and pick a display name). Not someone
    /// who logs in with Apple: they need no email, and Apple may not give one.
    var needsEmailSetup: Bool {
        isSignedIn && profileLoaded && !usesApple && (email == nil || !emailVerified)
    }

    /// Signed in with a verified email (or Apple) but no display name yet (e.g.
    /// sign-up was interrupted before the name step) — prompt for just the name.
    var needsDisplayName: Bool {
        isSignedIn && profileLoaded && (emailVerified || usesApple) && (displayName?.isEmpty ?? true)
    }

    /// Ask what friends can see: after every sign-up, and once on an older account that
    /// never chose.
    var asksPrivacy: Bool { isSignedIn && friendPrivacy == nil && (profileLoaded || isChoiceOpen) }

    /// Something still waits for the server.
    var isBehind: Bool { (isSignedIn && !profileLoaded) || hasUnsentLogouts }
    @Published private var hasUnsentLogouts = !SharedKeychain.unsentLogouts.isEmpty
    private var isSendingLogouts = false
    /// When the server last said who I am.
    private var refreshedAt: Date?
    /// How often something of my profile was changed here.
    private var changes = 0

    /// The newest privacy policy the server knows this account accepted.
    private var policyOnServer = 0
    private var isRefreshing = false
    private var isSendingPolicy = false
    /// The time zone the server has for this account, in minutes from UTC. Nil if it
    /// hasn't said.
    private var offsetOnServer: Int?
    private var isSendingOffset = false
    /// What someone is signing up with, to log in with once more where that is the only
    /// way to say the time zone. Only in memory, and only until the server has it.
    private var newLogin: (email: String, password: String)?
    /// Nobody's choice may be overtaken by "streak only until they choose".
    private var protecting: Task<Void, Never>?
    private var isChoosing = false

    private var token: String?
    private let api: APIClient
    private let phone: PushPhone
    let apple: AppleIDProviding
    private let store: PrayerStore

    private enum Keys {
        static let username = "authUsername"
    }

    init(store: PrayerStore, apple: AppleIDProviding? = nil, api: APIClient? = nil, phone: PushPhone? = nil) {
        self.store = store
        self.api = api ?? APIClient()
        self.phone = phone ?? ThisPhone()
        self.apple = apple ?? AppleID.provider()
        // The token lives in the shared Keychain; the username in the shared
        // App Group suite — both readable by the widget.
        token = SharedMigration.unmovedToken() ?? SharedKeychain.token
        username = AppGroup.defaults.string(forKey: Keys.username)
        // The Keychain outlives deleting the app; the username doesn't. A token
        // alone would look signed in while saving nothing, so ask for a login.
        if token != nil, username == nil {
            token = nil
            SharedKeychain.token = nil
            SharedKeychain.appleUserID = nil
            SharedMigration.forgetLegacyToken()
        }
        PushRegistrar.shared.onToken = { [weak self] deviceToken in
            Task { await self?.sendDeviceToken(deviceToken) }
        }
        if let token, let username {
            store.startSession(username: username, token: token)
            showSavedProfile(of: username)
            Task {
                await refreshMe()
                await registerForPushNotifications()
            }
        }
        if hasUnsentLogouts { Task { await sendLogouts() } }
    }

    // MARK: - Without internet

    /// What was last known about this account is there at once; `refreshMe` follows.
    private func showSavedProfile(of username: String) {
        isChoiceOpen = OpenPrivacyChoice(account: username).isOpen
        guard let saved = SavedProfile.file(of: username).load() else { return }
        friendCode = saved.friendCode
        email = saved.email
        emailVerified = saved.emailVerified
        displayName = saved.displayName
        avatarData = saved.photo
        friendPrivacy = saved.friendPrivacy
        friendsSee = saved.friendsSee
        hasPassword = saved.hasPassword
        usesApple = saved.usesApple
        showsSavedProfile = true
    }

    /// After every change, whoever made it: the server (`refreshMe`) or me here.
    private func keepProfile(isMine: Bool = true) {
        if isMine { changes += 1 }
        guard let username else { return }
        SavedProfile.file(of: username).save(SavedProfile(
            friendCode: friendCode, email: email, emailVerified: emailVerified, displayName: displayName,
            photo: avatarData, friendPrivacy: friendPrivacy, friendsSee: friendsSee,
            hasPassword: hasPassword, usesApple: usesApple))
    }

    /// Whatever waited for the internet goes on, and my profile is as fresh as it can be.
    /// On coming back to the app, and when the phone is connected again.
    func catchUp(now: Date = Date()) async {
        await sendLogouts()
        guard isSignedIn, !isRefreshing else { return }
        // Not each time someone looks at another app for a moment.
        if profileLoaded, let refreshedAt, abs(now.timeIntervalSince(refreshedAt)) < 5 * 60 {
            await sendAcceptedPolicy()
            await sendTimeZone()
        } else {
            await refreshMe()
        }
    }

    // MARK: - Friends

    /// Refresh the signed-in user's profile (friend code, avatar, email, name).
    func refreshMe() async {
        guard let token else { return }
        isRefreshing = true
        var before = changes
        var answer = try? await api.me(token: token)
        // What I changed meanwhile may not be in the answer yet.
        while answer != nil, before != changes, token == self.token {
            before = changes
            answer = try? await api.me(token: token)
        }
        if let me = answer, token == self.token {
            friendCode = me.friendCode
            avatarData = me.avatar.flatMap { Data(base64Encoded: $0) }
            if me.friendPrivacy == FriendPrivacy.full.rawValue { closeChoice() }   // on another phone
            friendPrivacy = isChoiceOpen ? nil : me.friendPrivacy
            friendsSee = me.friendsSee ?? me.friendPrivacy ?? FriendPrivacy.full.rawValue
            email = me.email
            emailVerified = me.emailVerified
            displayName = me.displayName
            hasPassword = me.hasPassword ?? true
            usesApple = me.usesApple ?? false
            policyOnServer = me.policyVersion ?? 0
            offsetOnServer = me.tzOffset
            profileLoaded = true
            showsSavedProfile = false
            refreshedAt = Date()
            persistSharedIdentity()
            keepProfile(isMine: false)
            if isChoiceOpen, me.friendsSee == nil, me.friendPrivacy == nil { protectNewAccount() }
        }
        isRefreshing = false
        await sendAcceptedPolicy()
        await sendTimeZone()
    }

    /// Tell the server which privacy policy was accepted on this phone. Only with one
    /// that says so do friends see which prayers were marked on past days. If it can't
    /// be sent now, it's tried again whenever the app is opened.
    func sendAcceptedPolicy() async {
        // A refresh under way says what the server knows, and then comes here itself.
        guard !isRefreshing, !isSendingPolicy else { return }
        isSendingPolicy = true
        defer { isSendingPolicy = false }
        // Again if a newer one was accepted, or someone else logged in, in the meantime.
        while let token = self.token {
            let accepted = UserDefaults.standard.integer(forKey: PrivacyPolicy.acceptedKey)
            guard accepted > policyOnServer else { return }
            let isSaved = (try? await api.acceptPolicy(version: accepted, token: token)) != nil
            guard token == self.token else { continue }
            guard isSaved else { return }
            policyOnServer = max(policyOnServer, accepted)
        }
    }

    /// Tell the server this phone's time zone if it has another one, so friends see the
    /// right "today": after travelling, when the clocks change, and for accounts made by
    /// email before 1.5, which it has as UTC. Tried again whenever the app is opened.
    func sendTimeZone() async {
        guard !isRefreshing, !isSendingOffset else { return }
        isSendingOffset = true
        defer { isSendingOffset = false }
        // Again if it changed, or someone else logged in, in the meantime.
        while let token = self.token {
            let offset = api.tzOffsetMinutes()
            guard offset != offsetOnServer else { return }
            var isSaved = false
            do {
                try await api.setTimeZone(offset: offset, token: token)
                isSaved = true
            } catch APIClient.APIError.server(_, status: 404) {
                isSaved = await sayTimeZoneByLoggingIn()
            } catch {}
            guard token == self.token else { continue }
            guard isSaved else { return }
            offsetOnServer = offset
            newLogin = nil
        }
    }

    /// A server from before 1.5 saves the time zone only when someone logs in, and an email
    /// sign-up isn't that. Friends would see an empty day every evening. So right after
    /// signing up, this logs in a second time, and out of that one again.
    private func sayTimeZoneByLoggingIn() async -> Bool {
        guard let newLogin, let email, newLogin.email.caseInsensitiveCompare(email) == .orderedSame else { return false }
        do {
            let second = try await api.authLogin(identifier: newLogin.email, password: newLogin.password)
            end(second.token)
            return second.username == username
        } catch APIClient.APIError.server(_, let status) where status < 500 && status != 429 {
            self.newLogin = nil   // it won't be any different later
            return false
        } catch {
            return false
        }
    }

    /// Mirror the signed-in identity into the shared App Group suite so the
    /// widget shows the right name/account.
    private func persistSharedIdentity() {
        if let username { AppGroup.defaults.set(username, forKey: Keys.username) }
        AppGroup.defaults.set(displayName ?? "", forKey: SharedKeys.displayName)
    }

    /// Set the user's friend-privacy mode and persist it on the backend. Only
    /// updates the local value on success, so the chooser stays up if it fails.
    func setFriendPrivacy(_ privacy: FriendPrivacy) async {
        guard let token else { return }
        isChoosing = true
        defer { isChoosing = false }
        await protecting?.value
        do {
            try await api.setFriendPrivacy(privacy.rawValue, token: token)
            guard token == self.token else { return }
            closeChoice()
            friendPrivacy = privacy.rawValue
            friendsSee = privacy.rawValue
            keepProfile()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func closeChoice() {
        if let username { OpenPrivacyChoice(account: username).close() }
        isChoiceOpen = false
    }

    /// Until someone new has chosen, friends see only the streak. The server does so by
    /// itself; one from before 1.5 shows them everything and has to be asked.
    private func protectNewAccount() {
        guard let token, protecting == nil, !isChoosing else { return }
        protecting = Task {
            let isSaved = (try? await api.setFriendPrivacy(FriendPrivacy.streakOnly.rawValue, token: token)) != nil
            protecting = nil
            guard isSaved, token == self.token, isChoiceOpen else { return }
            friendsSee = FriendPrivacy.streakOnly.rawValue
            keepProfile()
        }
    }

    /// The user's friends, as leaderboard entries.
    func friends() async throws -> [StreakEntry] {
        guard let token else { return [] }
        return try await api.fetchFriends(token: token).map(Self.entry(from:))
    }

    private static func entry(from f: APIClient.RemoteFriend) -> StreakEntry {
        StreakEntry(
            id: f.username,
            name: (f.displayName?.isEmpty == false ? f.displayName! : f.username),
            streak: f.streak,
            completedToday: Set(f.completedToday.compactMap(Prayer.init(rawValue:))),
            avatar: f.avatar.flatMap { Data(base64Encoded: $0) },
            nudgedToday: Set((f.nudgedToday ?? []).compactMap(Prayer.init(rawValue:))),
            privacy: FriendPrivacy.from(f.privacy),
            today: f.today,
            sameClock: f.sameClock,
            canNudge: f.canNudge.map { Set($0.compactMap(Prayer.init(rawValue:))) }
        )
    }

    func addFriend(code: String) async throws -> String? {
        guard let token else { return nil }
        return try await api.addFriend(code: code, token: token)
    }

    /// People who have requested to be your friend (id + display name).
    func friendRequests() async throws -> [FriendRequest] {
        guard let token else { return [] }
        return try await api.fetchRequests(token: token)
    }

    func acceptFriend(_ username: String) async throws {
        guard let token else { return }
        try await api.acceptFriend(username: username, token: token)
    }

    func declineFriend(_ username: String) async throws {
        guard let token else { return }
        try await api.declineFriend(username: username, token: token)
    }

    func removeFriend(_ username: String) async throws {
        guard let token else { return }
        try await api.removeFriend(username: username, token: token)
    }

    func reportFriend(_ username: String, reason: String = "") async throws {
        guard let token else { return }
        try await api.reportFriend(username: username, reason: reason, token: token)
    }

    /// Nudge a friend to pray a specific prayer (sends them a push notification).
    func nudge(username: String, prayer: String) async throws {
        guard let token else { return }
        try await api.nudge(username: username, prayer: prayer, token: token)
    }

    /// A month (YYYY-MM) of a user's prayers — yourself or a friend.
    func calendar(for username: String, month: String) async throws -> APIClient.FriendCalendar {
        guard let token else { return .init(username: username, month: month, days: [:], total: 0) }
        return try await api.friendCalendar(username: username, month: month, token: token)
    }

    // MARK: - Push notifications

    /// Ask for notification permission and register for remote (push) delivery.
    /// During first-run onboarding this stays quiet — the onboarding flow asks
    /// for notifications itself (via `enableNotifications`) so it can explain
    /// why before the system prompt appears.
    func registerForPushNotifications() async {
        guard OnboardingCoordinator.hasCompleted else { return }
        // Logged out while iOS was asking: then not for them.
        if await phone.askForNotifications(), isSignedIn { phone.register() }
    }

    /// Request notification permission now (used by the onboarding primer),
    /// register for push if granted, and send the device token. Returns whether
    /// permission was granted.
    @discardableResult
    func enableNotifications() async -> Bool {
        let granted = await phone.askForNotifications()
        if granted, isSignedIn {
            phone.register()
            if let deviceToken = PushRegistrar.shared.token {
                await sendDeviceToken(deviceToken)
            }
        }
        return granted
    }

    private func sendDeviceToken(_ deviceToken: String) async {
        guard let token else { return }
        try? await api.registerDeviceToken(deviceToken, token: token)
    }

    // MARK: - Email sign-up

    /// Step 1 of sign-up: send a verification code to the email.
    func signupStart(email: String, password: String) async throws {
        try await api.signupStart(email: email, password: password)
        newLogin = (email, password)
    }

    /// Step 2: verify the code. Returns the new (not-yet-committed) session so
    /// the caller can collect a display name before finishing.
    func signupVerify(email: String, code: String)
        async throws -> (token: String, username: String, friendCode: String?, email: String?) {
        let r = try await api.signupVerify(email: email, code: code)
        return (r.token, r.username, r.friendCode, r.email)
    }

    /// Step 3: set the display name (and photo) on the fresh session and commit it
    /// (sign in).
    func completeSignup(token: String, username: String, friendCode: String?, email: String?,
                        usesApple: Bool, displayName: String, photo: Data?) async throws {
        let saved = try await api.setDisplayName(displayName, token: token)
        let savedPhoto = await upload(photo, token: token)
        commitSession(token: token, username: username, friendCode: friendCode,
                      email: email, emailVerified: !usesApple || email != nil, displayName: saved,
                      hasPassword: !usesApple, usesApple: usesApple)
        AppleName.clear()
        avatarData = savedPhoto
        // Asked at once, and again at the next start if they close the app first.
        OpenPrivacyChoice(account: username).open()
        isChoiceOpen = true
        keepProfile()
        Task { await refreshMe() }
    }

    /// Leave sign-up at the last step. The account stays; logging in later asks for
    /// the name again.
    func discardSignupSession(token: String) {
        SharedKeychain.appleUserID = nil
        newLogin = nil
        end(token)
    }

    /// Resend a sign-up code.
    func resendSignupCode(email: String) async throws {
        try await api.resendCode(email: email, purpose: "signup")
    }

    /// The photo if it was saved. A photo that can't be saved never holds up the
    /// name: it can be added later.
    private func upload(_ photo: Data?, token: String) async -> Data? {
        guard let photo, (try? await api.setAvatar(jpeg: photo, token: token)) != nil else { return nil }
        return photo
    }

    // MARK: - Continue with Apple

    func appleNonce() async throws -> String { try await api.appleNonce() }

    /// Log a returning person straight in, and answer nil. For someone new, answer
    /// with their account, which still needs a name.
    func continueWithApple(_ proof: AppleProof)
        async throws -> (token: String, username: String, friendCode: String?, email: String?)? {
        let r = try await api.appleLogin(proof)
        try Task.checkCancellation()   // they went back in the meantime
        SharedKeychain.appleUserID = proof.userID
        guard !r.needsDisplayName else { return (r.token, r.username, r.friendCode, r.email) }
        AppleName.clear()
        commitSession(token: r.token, username: r.username, friendCode: r.friendCode,
                      email: r.email, emailVerified: r.emailVerified, displayName: r.displayName,
                      hasPassword: r.hasPassword, usesApple: true)
        await refreshMe()
        return nil
    }

    /// Whoever logged in with Apple on this phone may have stopped using their Apple
    /// ID with SmartSalat in Settings. Then they are signed out; the account and
    /// everything in it stays. `wasTold` is iOS saying so while the app is open.
    func checkAppleID(wasTold: Bool = false) async {
        guard isSignedIn, !isWorking, let userID = SharedKeychain.appleUserID else { return }
        let state = await apple.state(of: userID)
        // "Not found" alone isn't enough: it's also the answer when iOS can't look.
        guard state == .revoked || (wasTold && state == .notFound),
              isSignedIn, !isWorking, SharedKeychain.appleUserID == userID else { return }
        signOut()
        appleWasStopped = true
    }

    // MARK: - Password reset

    func forgotPassword(email: String) async throws {
        try await api.forgotPassword(email: email)
    }

    func resetPassword(email: String, code: String, newPassword: String) async throws {
        try await api.resetPassword(email: email, code: code, newPassword: newPassword)
    }

    /// Change the signed-in user's password (requires the current one).
    func changePassword(current: String, newPassword: String) async throws {
        guard let token else { return }
        try await api.changePassword(currentPassword: current, newPassword: newPassword, token: token)
    }

    // MARK: - Display name & email attach (signed in)

    /// Update the signed-in user's display name (Settings + the setup screens),
    /// and their photo if they picked one along the way.
    func updateDisplayName(_ name: String, photo: Data? = nil) async throws {
        guard let token else { return }
        let saved = try await api.setDisplayName(name, token: token)
        if let savedPhoto = await upload(photo, token: token) { avatarData = savedPhoto }
        displayName = saved
        persistSharedIdentity()
        keepProfile()
        WidgetReloader.reload()
    }

    /// Existing-user migration — send a code to an email being attached.
    func attachEmailStart(_ email: String) async throws {
        guard let token else { return }
        try await api.startEmail(email, token: token)
    }

    /// Verify the attached-email code. The local verified flag isn't flipped
    /// until `finishAccountSetup`, so the setup screen stays up through the
    /// display-name step.
    func attachEmailVerify(code: String) async throws {
        guard let token else { return }
        _ = try await api.verifyEmail(code: code, token: token)
    }

    /// Finish existing-user migration: set the display name, then adopt the
    /// verified email + name locally (dismissing the setup screen).
    func finishAccountSetup(email: String, displayName: String, photo: Data?) async throws {
        guard let token else { return }
        let saved = try await api.setDisplayName(displayName, token: token)
        if let savedPhoto = await upload(photo, token: token) { avatarData = savedPhoto }
        self.email = email
        self.emailVerified = true
        self.displayName = saved
        persistSharedIdentity()
        keepProfile()
    }

    /// Set or replace the signed-in user's profile picture (a small JPEG).
    func setAvatar(_ jpeg: Data) async {
        guard let token else { return }
        await perform {
            try await api.setAvatar(jpeg: jpeg, token: token)
            avatarData = jpeg
            keepProfile()
        }
    }

    func removeAvatar() async {
        guard let token else { return }
        await perform {
            try await api.removeAvatar(token: token)
            avatarData = nil
            keepProfile()
        }
    }

    /// Log in with an email address (or an old account's username), plus the password.
    func signIn(identifier: String, password: String) async throws {
        let r = try await api.authLogin(identifier: identifier, password: password)
        SharedKeychain.appleUserID = nil
        commitSession(token: r.token, username: r.username, friendCode: r.friendCode,
                      email: r.email, emailVerified: r.emailVerified ?? false,
                      displayName: r.displayName)
        // Load the rest of the profile (avatar, privacy) not in the login response.
        await refreshMe()
    }

    func signOut() {
        let ended = token
        clearSession()
        if let ended { end(ended) }
    }

    /// Log out on the server: now, or as soon as it can be reached.
    private func end(_ token: String) {
        SharedKeychain.unsentLogouts.append(token)
        hasUnsentLogouts = true
        Task { await sendLogouts() }
    }

    private func sendLogouts() async {
        guard !isSendingLogouts else { return }
        isSendingLogouts = true
        defer { isSendingLogouts = false }
        while let token = SharedKeychain.unsentLogouts.first {
            guard await api.logout(token: token) else { return }
            SharedKeychain.unsentLogouts.removeAll { $0 == token }
            hasUnsentLogouts = !SharedKeychain.unsentLogouts.isEmpty
        }
    }

    /// Permanently delete the account and all its data on the server, then
    /// return to the signed-out state. Leaves the session intact on failure.
    /// An account without a password is confirmed with Apple first; closing
    /// Apple's sheet changes nothing.
    func deleteAccount() async {
        guard let token else { return }
        await perform {
            if !profileLoaded { await refreshMe() }
            if isAppleOnly {
                let nonce = try await api.appleNonce()
                guard let proof = try await apple.ask(nonce: nonce, wantsNameAndEmail: false) else { return }
                try await api.deleteAccount(confirmedBy: proof, token: token)
            } else {
                try await api.deleteAccount(token: token)
            }
            if let username { OpenPrivacyChoice(account: username).close() }
            clearSession()
        }
    }

    private func clearSession() {
        PendingAuth.clear()
        // Nudges for this account stop here, also without internet.
        phone.unregister()
        if let username {
            SavedFriends(account: username).forget()
            SavedProfile.file(of: username).forget()
        }
        newLogin = nil
        token = nil
        username = nil
        displayName = nil
        email = nil
        emailVerified = false
        friendCode = nil
        friendPrivacy = nil
        friendsSee = nil
        isChoiceOpen = false
        policyOnServer = 0
        offsetOnServer = nil
        refreshedAt = nil
        profileLoaded = false
        showsSavedProfile = false
        avatarData = nil
        hasPassword = true
        usesApple = false
        SharedKeychain.token = nil
        SharedKeychain.appleUserID = nil
        SharedMigration.forgetLegacyToken()
        AppGroup.defaults.removeObject(forKey: Keys.username)
        AppGroup.defaults.removeObject(forKey: SharedKeys.displayName)
        SharedStore.saveLeaderboard([])
        store.endSession()
        WidgetReloader.reload()
    }

    /// Adopt a session (from login or completed sign-up) and start syncing.
    private func commitSession(token: String, username: String, friendCode: String?,
                               email: String?, emailVerified: Bool, displayName: String?,
                               hasPassword: Bool = true, usesApple: Bool = false) {
        PendingAuth.clear()
        self.hasPassword = hasPassword
        self.usesApple = usesApple
        appleWasStopped = false
        policyOnServer = 0
        offsetOnServer = nil
        self.token = token
        self.username = username
        self.friendCode = friendCode
        self.email = email
        self.emailVerified = emailVerified
        self.displayName = displayName
        avatarData = nil   // cleared now; loaded fresh for this account via refreshMe
        isChoiceOpen = OpenPrivacyChoice(account: username).isOpen
        SharedKeychain.token = token
        SharedMigration.forgetLegacyToken()
        persistSharedIdentity()
        store.startSession(username: username, token: token)
        WidgetReloader.reload()
        Task {
            await registerForPushNotifications()
            if let deviceToken = PushRegistrar.shared.token {
                await sendDeviceToken(deviceToken)
            }
        }
    }

    private func perform(_ action: () async throws -> Void) async {
        isWorking = true
        errorMessage = nil
        do {
            try await action()
        } catch {
            errorMessage = error.localizedDescription
        }
        isWorking = false
    }
}
