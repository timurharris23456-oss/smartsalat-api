//
//  SharedAppGroup.swift
//  salattracker
//
//  Identifiers and storage shared between the app and the widget extension.
//  The widget can't reach the app's `UserDefaults.standard`, so everything the
//  widget needs (saved location, calculation settings, records, leaderboard)
//  lives in a shared App Group suite. The auth token lives in a shared Keychain
//  access group instead — never in UserDefaults (see SharedKeychain).
//

import Foundation

enum AppGroup {
    /// App Group container id. Must match the App Group capability on both the
    /// app and the widget-extension targets.
    static let identifier = "group.timurmirabi.salattracker"

    /// Shared Keychain access group for the auth token. The `H832TKAU57` prefix
    /// is the Apple team id (not a secret) and matches the `$(AppIdentifierPrefix)`
    /// expansion in both targets' entitlements.
    static let keychainAccessGroup = "H832TKAU57.timurmirabi.salattracker.shared"

    /// Shared defaults suite. Falls back to `.standard` only if the App Group
    /// isn't provisioned (so the app still runs in that broken state).
    static let defaults: UserDefaults = UserDefaults(suiteName: identifier) ?? .standard

    /// On-disk container shared with the widget — used to cache profile photos.
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// Directory for cached friend/profile photos (created on demand).
    static var avatarsDirectory: URL? {
        guard let base = containerURL else { return nil }
        let dir = base.appendingPathComponent("avatars", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Custom URL scheme used for widget deep links (e.g. open add-friend).
    static let urlScheme = "smartsalat"
}

/// Keys stored in the shared App Group suite (read by the widget).
enum SharedKeys {
    static let latitude = "savedLatitude"
    static let longitude = "savedLongitude"
    static let selectedCity = "selectedCityData"
    static let calcMethod = "calcMethod"
    static let asrMadhab = "asrMadhab"
    static let username = "authUsername"
    static let displayName = "widgetDisplayName"
    /// The "Streak reminder" switch. On until it is turned off.
    static let streakReminder = "streakReminder"
    static let leaderboard = "widgetLeaderboard"
    static func records(for username: String) -> String { "prayerRecords_\(username)" }
    /// Days changed on this device that the server hasn't confirmed.
    static func unsyncedDays(for username: String) -> String { "unsyncedDays_\(username)" }
    /// The day a widget last got through to the server, and when.
    static func sentByWidget(for username: String) -> String { "sentByWidget_\(username)" }
    /// Set when records arrive from v1.3; cleared by the first successful sync.
    static func keepBothOnSync(for username: String) -> String { "keepBothOnSync_\(username)" }
}
