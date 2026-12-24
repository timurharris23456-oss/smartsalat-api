//
//  SharedMigration.swift
//  salattracker
//
//  One-time move of a pre-widget (v1.3) install's data from the app's private
//  UserDefaults into the shared App Group suite, and of the login token into the
//  shared Keychain, so updating keeps the streak, history, settings and login.
//
//  Two rules keep it safe: it only counts as done once there was something to
//  move, and the old copy of the token is kept until the Keychain has it.
//

import Foundation

enum SharedMigration {
    private static let flagKey = "didMigrateToAppGroup_v1"
    /// Set while the token couldn't be saved to the Keychain; retried each launch.
    private static let tokenPendingKey = "authTokenMovePending"
    private static let legacyTokenKey = "authToken"
    private static let recordsPrefix = "prayerRecords_"

    static func runIfNeeded() {
        run(from: .standard, to: AppGroup.defaults, saveToken: { SharedKeychain.save($0) })
    }

    /// The move itself, with its storage passed in so it can be tested.
    /// `saveToken` returns whether the token really reached the Keychain.
    static func run(from old: UserDefaults, to shared: UserDefaults,
                    saveToken: (String) -> Bool) {
        let firstRun = !shared.bool(forKey: flagKey)
        if firstRun {
            // Nothing to move: a fresh install, or storage that can't be read yet
            // (before the first unlock after a restart). Don't record it as done —
            // that would strand a real user's data — just look again next launch.
            guard hasLegacyData(old) else { return }
            copySettings(from: old, to: shared)
            copyRecords(from: old, to: shared)
        }

        moveToken(from: old, to: shared, firstRun: firstRun, saveToken: saveToken)
        shared.set(true, forKey: flagKey)
    }

    /// The v1.3 token when the Keychain refused it, so the user stays signed in
    /// for this launch. Nil in every normal case.
    static func unmovedToken(in old: UserDefaults = .standard,
                             shared: UserDefaults = AppGroup.defaults) -> String? {
        guard shared.bool(forKey: tokenPendingKey) else { return nil }
        return old.string(forKey: legacyTokenKey)
    }

    /// Drop any leftover v1.3 token — called on sign in and sign out, so an old
    /// login can never come back.
    static func forgetLegacyToken(in old: UserDefaults = .standard,
                                  shared: UserDefaults = AppGroup.defaults) {
        old.removeObject(forKey: legacyTokenKey)
        shared.removeObject(forKey: tokenPendingKey)
    }

    /// The Light / Dark / Dynamic choice from before the app was always dark.
    /// Nothing reads it any more; this removes that one key and nothing else.
    static func forgetAppearanceSetting(in old: UserDefaults = .standard) {
        old.removeObject(forKey: "appearanceMode")
    }

    // MARK: - Steps

    private static let settingKeys = [
        SharedKeys.latitude, SharedKeys.longitude, SharedKeys.selectedCity,
        SharedKeys.calcMethod, SharedKeys.asrMadhab, SharedKeys.username,
    ]

    private static func recordKeys(in old: UserDefaults) -> [String] {
        old.dictionaryRepresentation().keys.filter { $0.hasPrefix(recordsPrefix) }
    }

    private static func hasLegacyData(_ old: UserDefaults) -> Bool {
        (settingKeys + [legacyTokenKey]).contains { old.object(forKey: $0) != nil }
            || !recordKeys(in: old).isEmpty
    }

    private static func copySettings(from old: UserDefaults, to shared: UserDefaults) {
        for key in settingKeys where shared.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { shared.set(value, forKey: key) }
        }
    }

    /// Every account's cached days, not just the signed-in one: they may hold
    /// marks the server never received.
    private static func copyRecords(from old: UserDefaults, to shared: UserDefaults) {
        for key in recordKeys(in: old) where shared.data(forKey: key) == nil {
            guard let data = old.data(forKey: key) else { continue }
            shared.set(data, forKey: key)
            let username = String(key.dropFirst(recordsPrefix.count))
            shared.set(true, forKey: SharedKeys.keepBothOnSync(for: username))
        }
    }

    private static func moveToken(from old: UserDefaults, to shared: UserDefaults,
                                  firstRun: Bool, saveToken: (String) -> Bool) {
        guard let token = old.string(forKey: legacyTokenKey), !token.isEmpty else { return }
        // On the first run v1.3's token is the real login; anything already in the
        // Keychain is left over from an earlier install.
        if firstRun || shared.bool(forKey: tokenPendingKey) {
            guard saveToken(token) else {
                shared.set(true, forKey: tokenPendingKey)
                return
            }
        }
        // Safely in the Keychain: don't leave a copy of the login in UserDefaults.
        forgetLegacyToken(in: old, shared: shared)
    }
}
