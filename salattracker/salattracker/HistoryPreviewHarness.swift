//
//  HistoryPreviewHarness.swift
//  salattracker
//
//  DEBUG-only. Shows the History page on a fixed day with made-up prayers, without
//  signing in. Marking works; nothing is saved. Not compiled into release builds.
//
//  Launch with `-HISTORY_PREVIEW` and one of:
//    design          December 25, 2026, 1:24 PM, as drawn in the design
//    perfect         nothing missed
//    hardest         Fajr is the hardest
//    few             34 of 123, Isha 4 of 24 and Fajr 5 of 25
//    two             Fajr and Isha are the hardest, 5 of 25 each
//    even            all five about the same
//    soon            the second day
//    started         the first prayer was on December 14
//    new             never prayed
//    first           the first day of a month
//    leap            February 29, 2028
//    long            a Legend, in a month of six weeks
//    night           forty minutes after midnight
//  A friend's sheet: `-STREAKS_PREVIEW friend`, `mysheet` or `streakonly`.
//

#if DEBUG
import SwiftUI

struct HistoryPreviewHarness: View {
    private let sample: HistorySample
    @State private var records: [String: DayRecord]
    @State private var isOpen = true

    init(screen: String) {
        let sample = HistorySample(screen)
        self.sample = sample
        _records = State(initialValue: sample.records)
    }

    var body: some View {
        Button("Open History") { isOpen = true }
            .fullScreenCover(isPresented: $isOpen) {
                HistoryPage(records: records, streak: StreakMath.current(records: records, now: sample.now),
                            clock: PrayerClock(now: sample.now) { HistorySample.times(of: $0) },
                            onToggle: { prayer, day in
                                records[DayKey.string(for: day), default: DayRecord()].fard.formSymmetricDifference([prayer])
                            },
                            onClose: { isOpen = false })
            }
    }
}

struct HistorySample {
    var now = day(2026, 12, 25, 13, 24)
    var records: [String: DayRecord] = [:]

    init(_ screen: String) {
        switch screen.lowercased() {
        case "perfect":
            fill(40)
            mark(25, [.fajr, .dhuhr])
        case "hardest":
            fill(20)
            for day in [8, 11, 14, 15, 18, 21, 24] { mark(day, [.dhuhr, .asr, .maghrib, .isha]) }
            mark(10, [.fajr, .dhuhr, .asr, .maghrib])
            mark(25, [.fajr, .dhuhr])
        case "few", "two":
            // Asr is on, or the day is over and all five have come.
            let isTwo = screen.lowercased() == "two"
            now = isTwo ? Self.day(2026, 12, 25, 21, 30) : Self.day(2026, 12, 25, 14, 50)
            let days: [Prayer: [Int]] = [
                .fajr: [1, 6, 13, 19, 24], .dhuhr: [2, 4, 7, 9, 12, 15, 18, 22, 25], .asr: [1, 3, 8, 11, 14, 17, 20, 21, 23],
                .maghrib: [5, 7, 10, 13, 16, 19, 22], .isha: [4, 9, 16, 23] + (isTwo ? [12] : []),
            ]
            for day in 1...25 { mark(day, Set(Prayer.allCases.filter { days[$0]!.contains(day) })) }
        case "even":
            now = Self.day(2026, 12, 25, 21, 30)
            for day in 1...25 { mark(day, Set(Prayer.allCases.enumerated().filter { (day + $0.offset) % 5 < 2 }.map(\.element))) }
        case "soon":
            fill(2)
            mark(25, [.fajr])
        case "started":
            fill(12)
            mark(14, [.maghrib, .isha])
            mark(25, [.fajr])
        case "new":
            break
        case "first":
            now = Self.day(2026, 12, 1, 9, 10)
            fill(12)
            records["2026-12-01"] = DayRecord(fard: [.fajr])
        case "leap":
            now = Self.day(2028, 2, 29, 20, 30)
            fill(80)
        case "long":
            now = Self.day(2026, 8, 31, 22, 0)
            fill(1_132)
            records["2026-08-09"] = DayRecord(fard: [.dhuhr, .asr])
        case "night":
            now = Self.day(2026, 12, 25, 0, 40)
            fill(20)
            records["2026-12-25"] = nil
        default:
            fill(56)
            records["2026-12-05"] = nil
            for (day, count) in [(3, 4), (8, 4), (11, 3), (14, 4), (18, 3), (21, 3), (24, 4), (25, 2)] {
                mark(day, Set(Prayer.allCases.prefix(count)))
            }
        }
    }

    /// All five on so many days up to today.
    private mutating func fill(_ count: Int) {
        for back in 0..<count {
            let date = Calendar.current.date(byAdding: .day, value: -back, to: now)!
            records[DayKey.string(for: date)] = DayRecord(fard: Set(Prayer.allCases))
        }
    }

    private mutating func mark(_ day: Int, _ prayers: Set<Prayer>) {
        records[String(format: "2026-12-%02d", day)] = DayRecord(fard: prayers)
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func times(of day: Date) -> [Prayer: Date] {
        func at(_ hour: Int, _ minute: Int) -> Date {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }
        return [.fajr: at(6, 2), .dhuhr: at(12, 11), .asr: at(14, 37), .maghrib: at(16, 54), .isha: at(18, 14)]
    }
}
#endif
