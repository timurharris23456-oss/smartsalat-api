//
//  AuthManager.swift
//  salattracker
//
//  Owns the signed-in session and drives the PrayerStore's account sync.
//

import Foundation
import Combine
import UIKit

@MainActor
final class AuthManager: ObservableObject {
    @Published private(set) var username: String?
    @Published private(set) var friendCode: String?
    @Published private(set) var avatarData: Data?
    /// The user's own friend-privacy mode as the server has it: "full",
    /// "streak_only", or nil if never chosen (prompt them to pick).
    @Published private(set) var friendPrivacy: String?
    /// True once /me has returned, so callers can tell "not loaded yet" from
    /// "loaded and unset".
    @Published private(set) var profileLoaded = false
    @Published var errorMessage: String?
    @Published var isWorking = false

    var isSignedIn: Bool { token != nil }

    private var token: String?
    private let api = APIClient()
    private let store: PrayerStore

    private enum Keys {
        static let token = "authToken"
        static let username = "authUsername"
    }

    init(store: PrayerStore) {
        self.store = store
        token = UserDefaults.standard.string(forKey: Keys.token)
        username = UserDefaults.standard.string(forKey: Keys.username)
        PushRegistrar.shared.onToken = { [weak self] deviceToken in
            Task { await self?.sendDeviceToken(deviceToken) }
        }
        if let token, let username {
            store.startSession(username: username, token: token)
            Task {
                await refreshMe()
                await registerForPushNotifications()
            }
        }
    }

    // MARK: - Friends

    /// Refresh the signed-in user's own friend code from the server.
    func refreshMe() async {
        guard let token else { return }
        if let me = try? await api.me(token: token) {
            friendCode = me.friendCode
            avatarData = me.avatar.flatMap { Data(base64Encoded: $0) }
            friendPrivacy = me.friendPrivacy
            profileLoaded = true
        }
    }

    /// Check whether a candidate username is free (for the change-username UI).
    func checkUsernameAvailable(_ name: String) async -> APIClient.UsernameAvailability? {
        guard let token else { return nil }
        return try? await api.usernameAvailable(name, token: token)
    }

    /// Rename the account, adopt the fresh token/username, and re-sync. Throws on
    /// failure (taken, invalid, or the 30-day limit) so the caller can show it.
    func changeUsername(to newName: String) async throws {
        guard let token else { return }
        let resp = try await api.changeUsername(newName, token: token)
        self.token = resp.token
        self.username = resp.username
        UserDefaults.standard.set(resp.token, forKey: Keys.token)
        UserDefaults.standard.set(resp.username, forKey: Keys.username)
        if let fc = resp.friendCode { friendCode = fc }
        // Repoint the prayer store at the renamed account (new cache key + resync).
        store.startSession(username: resp.username, token: resp.token)
        await refreshMe()
    }

    /// Set the user's friend-privacy mode and persist it on the backend. Only
    /// updates the local value on success, so the chooser stays up if it fails.
    func setFriendPrivacy(_ privacy: FriendPrivacy) async {
        guard let token else { return }
        do {
            try await api.setFriendPrivacy(privacy.rawValue, token: token)
            friendPrivacy = privacy.rawValue
        } catch {
            errorMessage = error.localizedDescription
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
            name: f.username,
            streak: f.streak,
            completedToday: Set(f.completedToday.compactMap(Prayer.init(rawValue:))),
            avatar: f.avatar.flatMap { Data(base64Encoded: $0) },
            nudgedToday: Set((f.nudgedToday ?? []).compactMap(Prayer.init(rawValue:))),
            privacy: FriendPrivacy.from(f.privacy)
        )
    }

    func addFriend(code: String) async throws {
        guard let token else { return }
        try await api.addFriend(code: code, token: token)
    }

    /// Usernames of people who have requested to be your friend.
    func friendRequests() async throws -> [String] {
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

    /// A month (YYYY-MM) of prayer counts for a user — yourself or a friend.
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
        let granted = await NotificationScheduler.shared.requestPermission()
        if granted {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// Request notification permission now (used by the onboarding primer),
    /// register for push if granted, and send the device token. Returns whether
    /// permission was granted.
    @discardableResult
    func enableNotifications() async -> Bool {
        let granted = await NotificationScheduler.shared.requestPermission()
        if granted {
            UIApplication.shared.registerForRemoteNotifications()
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

    func register(username: String, password: String, avatar: Data? = nil) async {
        await perform {
            try await api.register(username: username, password: password)
            let auth = try await api.login(username: username, password: password)
            finishSignIn(auth)
            // Upload the chosen profile picture, if any, now that we're signed in.
            if let avatar, let token {
                try await api.setAvatar(jpeg: avatar, token: token)
                avatarData = avatar
            }
        }
    }

    /// Set or replace the signed-in user's profile picture (a small JPEG).
    func setAvatar(_ jpeg: Data) async {
        guard let token else { return }
        await perform {
            try await api.setAvatar(jpeg: jpeg, token: token)
            avatarData = jpeg
        }
    }

    func removeAvatar() async {
        guard let token else { return }
        await perform {
            try await api.removeAvatar(token: token)
            avatarData = nil
        }
    }

    func signIn(username: String, password: String) async {
        await perform {
            let auth = try await api.login(username: username, password: password)
            finishSignIn(auth)
        }
        // Load the account's profile picture (not part of the login response).
        if isSignedIn { await refreshMe() }
    }

    func signOut() {
        if let token {
            Task { await api.logout(token: token) }
        }
        clearSession()
    }

    /// Permanently delete the account and all its data on the server, then
    /// return to the signed-out state. Leaves the session intact on failure.
    func deleteAccount() async {
        guard let token else { return }
        await perform {
            try await api.deleteAccount(token: token)
            clearSession()
        }
    }

    private func clearSession() {
        token = nil
        username = nil
        avatarData = nil
        UserDefaults.standard.removeObject(forKey: Keys.token)
        UserDefaults.standard.removeObject(forKey: Keys.username)
        store.endSession()
    }

    private func finishSignIn(_ auth: APIClient.AuthResponse) {
        token = auth.token
        username = auth.username
        friendCode = auth.friendCode
        avatarData = nil   // cleared now; loaded fresh for this account via refreshMe
        UserDefaults.standard.set(auth.token, forKey: Keys.token)
        UserDefaults.standard.set(auth.username, forKey: Keys.username)
        store.startSession(username: auth.username, token: auth.token)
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
