//
//  RecordMerge.swift
//  salattracker
//
//  Pure rules for combining this device's prayer records with the server's, so a
//  mark the server hasn't received yet (offline, slow server, app closed early,
//  or made from the widget) is never overwritten. No UI or storage here.
//

import Foundation

enum RecordMerge {
    struct Result: Equatable {
        var records: [String: DayRecord]
        /// Days the server doesn't have in this form yet.
        var toUpload: Set<String>
    }

    /// The server wins, except for days it can't know about yet:
    /// - `unsynced` days were changed here and not confirmed, so this device wins.
    /// - Days only this device has are kept (the server never deletes a day).
    /// - With `keepBoth` (the first sync after updating from v1.3, which didn't
    ///   track unsynced days) a day that differs keeps the marks from both sides.
    static func merge(local: [String: DayRecord], remote: [String: DayRecord],
                      unsynced: Set<String>, keepBoth: Bool) -> Result {
        var records = remote
        var toUpload: Set<String> = []
        for (day, mine) in local {
            guard let theirs = remote[day] else {
                records[day] = mine
                toUpload.insert(day)
                continue
            }
            guard mine != theirs else { continue }
            if unsynced.contains(day) {
                records[day] = mine
            } else if keepBoth {
                records[day] = DayRecord(fard: mine.fard.union(theirs.fard),
                                         sunnah: mine.sunnah.union(theirs.sunnah),
                                         witr: mine.witr || theirs.witr)
            }
            if records[day] != theirs { toUpload.insert(day) }
        }
        return Result(records: records, toUpload: toUpload)
    }
}
