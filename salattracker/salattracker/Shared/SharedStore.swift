//
//  SharedStore.swift
//  salattracker
//
//  Reads/writes the data the widget needs from the shared App Group suite and
//  container: the signed-in user's records, display name, the leaderboard
//  snapshot, and cached profile photos. The app writes; the widget reads (and
//  the "tap to mark" intent writes records back).
//

import Foundation

enum SharedStore {

    // MARK: - Identity

    static var username: String? { AppGroup.defaults.string(forKey: SharedKeys.username) }
    static var displayName: String? { AppGroup.defaults.string(forKey: SharedKeys.displayName) }

    // MARK: - Records

    /// The signed-in user's prayer records, keyed "yyyy-MM-dd".
    static func records() -> [String: DayRecord] {
        guard let user = username else { return [:] }
        return records(for: user)
    }

    static func records(for username: String) -> [String: DayRecord] {
        guard let data = AppGroup.defaults.data(forKey: SharedKeys.records(for: username)),
              let decoded = try? JSONDecoder().decode([String: DayRecord].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func saveRecords(_ records: [String: DayRecord], for username: String) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        AppGroup.defaults.set(data, forKey: SharedKeys.records(for: username))
    }

    // MARK: - Unsynced days

    /// Days changed on this device that the server hasn't confirmed yet. Kept so
    /// a failed upload is retried instead of being overwritten by the next sync.
    static func unsyncedDays(for username: String) -> Set<String> {
        Set(AppGroup.defaults.stringArray(forKey: SharedKeys.unsyncedDays(for: username)) ?? [])
    }

    static func markUnsynced(_ days: Set<String>, for username: String) {
        saveUnsynced(unsyncedDays(for: username).union(days), for: username)
    }

    static func markSynced(_ days: Set<String>, for username: String) {
        saveUnsynced(unsyncedDays(for: username).subtracting(days), for: username)
    }

    /// The server has this day from a widget, so it isn't sent again: by then another
    /// phone or iPad may have added to it. Not if it was changed in the meantime.
    static func widgetSent(_ record: DayRecord, on day: String, for username: String, now: Date = Date()) {
        guard records(for: username)[day] == record else { return }
        AppGroup.defaults.set([day: now.timeIntervalSince1970], forKey: SharedKeys.sentByWidget(for: username))
        markSynced([day], for: username)
    }

    /// Days a widget has sent since `date`. What was asked for before that is older.
    static func daysSentByWidget(since date: Date, for username: String) -> Set<String> {
        let sent = AppGroup.defaults.dictionary(forKey: SharedKeys.sentByWidget(for: username)) as? [String: Double]
        return Set((sent ?? [:]).filter { $0.value >= date.timeIntervalSince1970 }.keys)
    }

    private static func saveUnsynced(_ days: Set<String>, for username: String) {
        AppGroup.defaults.set(days.sorted(), forKey: SharedKeys.unsyncedDays(for: username))
    }

    // MARK: - Leaderboard snapshot

    static func saveLeaderboard(_ entries: [LeaderEntry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        AppGroup.defaults.set(data, forKey: SharedKeys.leaderboard)
    }

    static func leaderboard() -> [LeaderEntry] {
        guard let data = AppGroup.defaults.data(forKey: SharedKeys.leaderboard),
              let decoded = try? JSONDecoder().decode([LeaderEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    // MARK: - Cached profile photos

    /// Write (or clear) a cached JPEG for `id`; returns its file name.
    @discardableResult
    static func cacheAvatar(_ jpeg: Data?, for id: String) -> String? {
        guard let dir = AppGroup.avatarsDirectory else { return nil }
        let name = safeFileName(id) + ".jpg"
        let url = dir.appendingPathComponent(name)
        if let jpeg {
            try? jpeg.write(to: url)
            return name
        }
        try? FileManager.default.removeItem(at: url)
        return nil
    }

    /// The on-disk URL for a cached avatar file, if it exists.
    static func avatarURL(_ fileName: String?) -> URL? {
        guard let fileName, !fileName.isEmpty, let dir = AppGroup.avatarsDirectory else { return nil }
        let url = dir.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func safeFileName(_ id: String) -> String {
        let allowed = CharacterSet.alphanumerics
        return String(id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}
