//
//  SharedMigration.swift
//  salattracker
//
//  One-time copy of existing settings from the app's private UserDefaults into
//  the shared App Group suite (and the token into the shared Keychain), so users
//  updating from a pre-widget build keep their city, location and settings.
//

import Foundation

enum SharedMigration {
    private static let flagKey = "didMigrateToAppGroup_v1"

    static func runIfNeeded() {
        let shared = AppGroup.defaults
        guard !shared.bool(forKey: flagKey) else { return }
        let std = UserDefaults.standard

        // Location (Doubles) and city/settings (Data / String) — not server-backed.
        for key in [SharedKeys.latitude, SharedKeys.longitude] {
            if shared.object(forKey: key) == nil, let value = std.object(forKey: key) {
                shared.set(value, forKey: key)
            }
        }
        if shared.data(forKey: SharedKeys.selectedCity) == nil,
           let data = std.data(forKey: SharedKeys.selectedCity) {
            shared.set(data, forKey: SharedKeys.selectedCity)
        }
        for key in [SharedKeys.calcMethod, SharedKeys.asrMadhab, SharedKeys.username] {
            if shared.string(forKey: key) == nil, let value = std.string(forKey: key) {
                shared.set(value, forKey: key)
            }
        }

        // The signed-in user's cached records (also re-synced from the server).
        if let user = shared.string(forKey: SharedKeys.username) {
            let recordsKey = SharedKeys.records(for: user)
            if shared.data(forKey: recordsKey) == nil, let data = std.data(forKey: recordsKey) {
                shared.set(data, forKey: recordsKey)
            }
        }

        // The auth token moves to the shared Keychain.
        if SharedKeychain.token == nil, let token = std.string(forKey: "authToken"), !token.isEmpty {
            SharedKeychain.token = token
        }

        shared.set(true, forKey: flagKey)
    }
}
