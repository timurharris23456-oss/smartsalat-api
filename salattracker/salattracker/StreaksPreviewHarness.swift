//
//  StreaksPreviewHarness.swift
//  salattracker
//
//  DEBUG-only. Shows the SalatStreaks page with made-up friends, without signing in and
//  without a server. Not compiled into release builds.
//
//  Launch with `-STREAKS_PREVIEW` and one of:
//    A … L           the twelve screens of the design
//    starter, bronze, silver, gold, platinum, emerald, diamond, legend
//    fromprayer      today's first prayer was marked elsewhere, so the flame lights up
//    rankup          the same, and it earns Platinum
//    markrank        nothing prayed yet; "Mark" earns Platinum
//    update          Gold from before there were ranks, nothing prayed yet
//    again           a lost Gold streak, and today's prayer earns Bronze once more
//    zero            friends whose streak is over: their flames are out
//    new             never prayed, no friends
//    requests        three people waiting
//    gap, night      between sunrise and Dhuhr; after midnight
//    fifty, long     fifty friends; long names and streaks over 1,000
//    offline, unreachable, loading, failed
//    waiting         yesterday's list is on screen, and the server hasn't answered yet
//    friend, mysheet, streakonly
//                    a friend's sheet on December 25, my own, and one that shares less
//    nomonth, slowmonth, oldserver
//                    a friend's sheet while their month can't be loaded, takes long, or
//                    comes from a server that says only how many prayers, not which
//

#if DEBUG
import SwiftUI
import UIKit

struct StreaksPreviewHarness: View {
    private let sample: StreaksSample
    private let memory: StreakMemory
    @State private var records: [String: DayRecord]
    @State private var selectedTab: AppTab = .streaks
    @State private var opensFriends = false
    @StateObject private var model: StreaksModel

    init(screen: String) {
        let sample = StreaksSample(screen)
        self.sample = sample
        // Starts afresh each time, and touches nothing of the app's own.
        let defaults = UserDefaults(suiteName: "streaks.preview")!
        defaults.removePersistentDomain(forName: "streaks.preview")
        let memory = StreakMemory(account: "preview", defaults: defaults)
        if sample.isLitUp { memory.litUp(on: DayKey.string(for: sample.now)) }
        if let rank = sample.shownRank { memory.rankWasSeen(rank, on: sample.shownDay ?? DayKey.string(for: sample.now)) }
        self.memory = memory
        _records = State(initialValue: sample.records)
        _model = StateObject(wrappedValue: {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("streaks.preview")
            let saved = SavedFriends(account: "preview", folder: folder)
            saved.forget()
            if sample.answer == .offline || sample.answer == .unreachable || sample.savedDay != nil {
                saved.save(.init(day: sample.savedDay ?? DayKey.string(for: sample.now), friends: sample.friends, requests: []))
            }
            return StreaksModel(service: PreviewFriends(sample), account: "preview", defaults: defaults,
                                folder: folder, retryAfter: .seconds(0.2), now: sample.now)
        }())
    }

    var body: some View {
        StreaksPage(records: records, now: sample.now, moment: sample.moment,
                    isFriday: IslamicDay.isFriday(sample.now, in: .current), model: model,
                    myName: "Timur", myPhoto: sample.isDrawn ? StreaksSample.photo(1) : nil, myCode: "583267", memory: memory,
                    opensFriends: $opensFriends, opening: sample.sheet, startsSmall: sample.startsSmall,
                    onMark: { records[DayKey.string(for: sample.now), default: DayRecord()].fard.insert($0) })
            .task { await model.load(now: sample.now) }
            .safeAreaInset(edge: .bottom, spacing: 0) { FloatingTabBar(selectedTab: $selectedTab) }
    }
}

struct StreaksSample {
    enum Answer { case list, offline, unreachable, nothing, failure }

    var now = at(17, 9)
    var moment = PrayerMoment.current(.maghrib, ends: at(18, 25))
    var records: [String: DayRecord] = [:]
    var friends: [StreakEntry] = []
    var requests: [FriendRequest] = []
    var sheet: StreaksPage.PageSheet?
    var startsSmall = false
    var isLitUp = true
    var shownRank: StreakRank? = .legend
    /// Nil for today.
    var shownDay: String?
    var answer = Answer.list
    /// The day of the list that is on screen first, if it's another one.
    var savedDay: String?
    /// For a friend's months.
    var months = Answer.list
    var saysWhichPrayers = true
    var isDrawn = true

    init(_ screen: String) {
        records = Self.days(43, week: [5, 5, 4, 5, 4])
        friends = Self.evening
        switch screen.lowercased() {
        case "b", "update":
            noon()
            records = Self.days(43, week: [5, 5, 4, 5, 0])
        case "c":
            noon()
            records = Self.days(45, week: [4, 2, 1, 0, 0])
        case "d":
            startsSmall = true
        case "e":
            requests = [FriendRequest(id: "zaid", name: "zaid")]
        case "f":
            requests = [FriendRequest(id: "zaid", name: "zaid")]
            sheet = .friends
        case "g":
            sheet = .person("yusuf")
        case "h":
            records = Self.days(2, week: [0, 0, 0, 2, 4])
            friends = [Self.friend("ahmed", 0, 12, [.fajr, .dhuhr, .asr, .maghrib])]
        case "i":
            sheet = .ranks
        case "j":
            records = Self.days(60, week: [5, 5, 4, 5, 4])
            shownRank = .gold
        case "k", "silver": records = Self.days(12, week: [5, 5, 4, 5, 4])
        case "l", "diamond": records = Self.days(214, week: [5, 5, 4, 5, 4])
        case "starter": records = Self.days(2, week: [0, 0, 0, 2, 4])
        case "bronze": records = Self.days(5, week: [5, 5, 4, 5, 4])
        case "platinum": records = Self.days(64, week: [5, 5, 4, 5, 4])
        case "emerald": records = Self.days(120, week: [5, 5, 4, 5, 4])
        case "legend": records = Self.days(372, week: [5, 5, 4, 5, 4])
        case "fromprayer":
            isLitUp = false
        case "rankup":
            records = Self.days(60, week: [5, 5, 4, 5, 1])
            isLitUp = false
            shownRank = .gold
        case "markrank":
            noon()
            records = Self.days(60, week: [5, 5, 4, 5, 0])
            isLitUp = false
            shownRank = .gold
        case "again":
            records = Self.days(3, week: [0, 0, 5, 5, 1]).merging(Self.days(43, before: 6, week: [])) { new, _ in new }
            isLitUp = false
            shownRank = .gold
            shownDay = "2026-12-05"
        case "zero":
            friends = Self.evening + [Self.friend("zaid", 6, 0, [.maghrib]), Self.friend("sami", 1, 0, [])]
            startsSmall = true
        case "new":
            records = [:]
            friends = []
            shownRank = nil
        case "requests":
            requests = ["zaid", "Abdullah Al-Rahman", "maryam"].map { FriendRequest(id: $0, name: $0) }
        case "gap":
            now = Self.at(9, 30)
            moment = .afterFajr
            records = Self.days(43, week: [5, 5, 4, 5, 0])
            friends = Self.morning
        case "night":
            now = Self.at(0, 40)
            moment = .beforeFajr(Self.at(5, 52))
            records = Self.days(43, week: [5, 5, 4, 5, 0])
            friends = Self.evening.map { $0.on(DayKey.string(for: now)) }
        case "fifty":
            friends = (1...50).map { index in
                Self.friend("friend \(index)", index % 7, index * 9 % 420, Array(Prayer.allCases.prefix(index % 6)))
            }
        case "long":
            isDrawn = false
            friends = [
                StreakEntry(id: "a", name: "Muhammad Abdur-Rahman ibn Abdullah", streak: 1_024, completedToday: [.fajr, .dhuhr]),
                StreakEntry(id: "b", name: "Fatimah Az-Zahra", streak: 12_345, completedToday: Set(Prayer.allCases)),
                StreakEntry(id: "c", name: "Khadijah bint Khuwaylid", streak: 187, completedToday: [], privacy: .streakOnly),
                StreakEntry(id: "d", name: "عبد الرحمن", streak: 18, completedToday: [.fajr], nudgedToday: [.maghrib]),
            ]
            records = Self.days(1_132, week: [5, 5, 4, 5, 3])
        case "friend", "mysheet", "streakonly", "nomonth", "slowmonth", "oldserver":
            now = Self.at(13, 24, day: 25)
            moment = .current(.dhuhr, ends: Self.at(14, 37, day: 25))
            friends = [Self.friend("ahmed", 0, 64, [.fajr, .dhuhr]), Self.friend("yusuf", 2, 40, [.fajr]),
                       StreakEntry(id: "bilal", name: "bilal", streak: 22, completedToday: [], avatar: Self.photo(3), privacy: .streakOnly)]
            records = Self.days(44, week: [5, 5, 4, 5, 4])
            records["2026-12-25"] = DayRecord(fard: [.fajr])
            records["2026-12-08"] = DayRecord(fard: [.dhuhr, .asr, .isha])
            sheet = .person(["mysheet": "you", "streakonly": "bilal"][screen.lowercased()] ?? "yusuf")
            months = ["nomonth": .failure, "slowmonth": .nothing][screen.lowercased()] ?? .list
            saysWhichPrayers = screen.lowercased() != "oldserver"
        case "offline": answer = .offline
        case "unreachable": answer = .unreachable
        case "loading": answer = .nothing
        case "waiting":
            answer = .nothing
            savedDay = "2026-12-23"
        case "failed": answer = .failure
        default: break
        }
        if screen.lowercased() == "update" { shownRank = nil }
    }

    /// The middle of the day, with Dhuhr on.
    private mutating func noon() {
        now = Self.at(13, 20)
        moment = .current(.dhuhr, ends: Self.at(14, 41))
        friends = Self.midday
        isLitUp = false
    }

    // MARK: Friends

    private static let evening = [
        friend("ahmed", 0, 64, [.fajr, .dhuhr, .asr, .maghrib]),
        friend("yusuf", 2, 39, [.fajr, .dhuhr, .asr]),
        friend("bilal", 3, 22, [.fajr, .dhuhr, .asr, .maghrib]),
        friend("omar", 4, 6, [.dhuhr, .asr], nudged: [.maghrib]),
        friend("hamza", 5, 1, [.fajr, .asr, .maghrib]),
    ]

    private static let midday = [
        friend("ahmed", 0, 64, [.fajr, .dhuhr]),
        friend("yusuf", 2, 38, [.fajr], nudged: [.dhuhr]),
        friend("bilal", 3, 22, [.fajr, .dhuhr]),
        friend("omar", 4, 5, []),
        friend("hamza", 5, 1, [.dhuhr]),
    ]

    private static let morning = [
        friend("ahmed", 0, 64, [.fajr]), friend("yusuf", 2, 38, []), friend("bilal", 3, 22, [.fajr]),
        friend("omar", 4, 5, []), friend("hamza", 5, 1, [.fajr]),
    ]

    private static func friend(_ name: String, _ look: Int, _ streak: Int, _ prayed: [Prayer],
                               nudged: Set<Prayer> = []) -> StreakEntry {
        StreakEntry(id: name, name: name, streak: streak, completedToday: Set(prayed), avatar: photo(look),
                    nudgedToday: nudged)
    }

    /// December, all green but for a few days. The first prayer was on November 9.
    static func calendar(_ month: String) -> [String: Int] {
        guard month >= "2026-11" else { return [:] }
        var days: [String: Int] = [:]
        for day in (month == "2026-12" ? 1...24 : 9...30) { days[String(format: "%@-%02d", month, day)] = 5 }
        if month == "2026-12" {
            for (day, count) in [(4, 4), (9, 4), (12, 2), (17, 4), (22, 4)] {
                days[String(format: "2026-12-%02d", day)] = count
            }
        }
        return days
    }

    // MARK: Days

    /// Thursday, December 24, 2026.
    private static func at(_ hour: Int, _ minute: Int, day: Int = 24) -> Date {
        Calendar(identifier: .gregorian)
            .date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// So many days in a row, up to today or `before` that many days ago. `week` is how
    /// many were prayed from Sunday to today.
    private static func days(_ count: Int, before: Int = 0, week: [Int]) -> [String: DayRecord] {
        let calendar = Calendar(identifier: .gregorian)
        var records: [String: DayRecord] = [:]
        for back in 0..<count {
            let date = calendar.date(byAdding: .day, value: -(back + before), to: at(12, 0))!
            let index = week.count - 1 - back
            let prayed = index >= 0 ? week[index] : [5, 5, 4, 5, 3][back % 5]
            records[DayKey.string(for: date)] = DayRecord(fard: Set(Prayer.allCases.prefix(prayed)))
        }
        return records
    }

    // MARK: Photos

    /// A drawn person, so nobody's photo is needed.
    static func photo(_ look: Int) -> Data {
        let backs: [(UInt, UInt)] = [(0x7DB6E2, 0x3E6E9E), (0xF0B884, 0xB9743F), (0x93D3A6, 0x4B8F63), (0xB49CE6, 0x6C53A8),
                                     (0xEBD07A, 0xA98C33), (0x7FD0CC, 0x37827F), (0xEFA0B0, 0xB25A6E)]
        let skins: [UInt] = [0xC98F68, 0xF2C4A0, 0x8A5638, 0x6B3F29, 0xE9BE98, 0xB87A52, 0xD9A074]
        let (top, bottom) = backs[look % backs.count]
        let size = CGSize(width: 264, height: 264)
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
            let cg = context.cgContext
            let colors = [UIColor(Color(hex: top)).cgColor, UIColor(Color(hex: bottom)).cgColor] as CFArray
            cg.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors, locations: nil)!,
                                  start: .zero, end: CGPoint(x: 0, y: 264), options: [])
            UIColor(Color(hex: 0x1B1614)).setFill()
            UIBezierPath(ovalIn: CGRect(x: 40, y: 190, width: 184, height: 150)).fill()
            UIColor(Color(hex: skins[look % skins.count])).setFill()
            UIBezierPath(roundedRect: CGRect(x: 110, y: 150, width: 44, height: 56), cornerRadius: 16).fill()
            UIBezierPath(ovalIn: CGRect(x: 87, y: 68, width: 90, height: 112)).fill()
            UIColor(Color(hex: 0x17110E)).setFill()
            let hair = UIBezierPath()
            hair.move(to: CGPoint(x: 83, y: 112))
            hair.addCurve(to: CGPoint(x: 181, y: 112), controlPoint1: CGPoint(x: 78, y: 34), controlPoint2: CGPoint(x: 186, y: 34))
            hair.addCurve(to: CGPoint(x: 83, y: 112), controlPoint1: CGPoint(x: 166, y: 82), controlPoint2: CGPoint(x: 100, y: 82))
            hair.fill()
        }
    }
}

/// Friends that answer from memory.
@MainActor
private final class PreviewFriends: FriendsService {
    private var sample: StreaksSample

    init(_ sample: StreaksSample) { self.sample = sample }

    func friends() async throws -> [StreakEntry] {
        switch sample.answer {
        case .list: return sample.friends
        case .offline: throw APIClient.APIError.offline
        case .unreachable, .failure: throw APIClient.APIError.unreachable
        case .nothing:
            try await Task.sleep(for: .seconds(3_600))
            return []
        }
    }

    func friendRequests() async throws -> [FriendRequest] { sample.requests }

    func addFriend(code: String) async throws -> String? {
        try await Task.sleep(for: .seconds(0.6))
        if code == "000000" { throw APIClient.APIError.server("No user found with that code.", status: 404) }
        return "someone"
    }

    func acceptFriend(_ username: String) async throws {
        try await declineFriend(username)
        sample.friends.append(StreakEntry(id: username, name: username, streak: 9, completedToday: [.fajr]))
    }

    func declineFriend(_ username: String) async throws { sample.requests.removeAll { $0.id == username } }
    func removeFriend(_ username: String) async throws { sample.friends.removeAll { $0.id == username } }
    func reportFriend(_ username: String, reason: String) async throws {}

    func nudge(username: String, prayer: String) async throws {
        guard let index = sample.friends.firstIndex(where: { $0.id == username }), let prayer = Prayer(rawValue: prayer) else { return }
        sample.friends[index].nudgedToday.insert(prayer)
    }

    func calendar(for username: String, month: String) async throws -> APIClient.FriendCalendar {
        if sample.months == .failure { throw APIClient.APIError.unreachable }
        if sample.months == .nothing { try await Task.sleep(for: .seconds(3_600)) }
        let days = StreaksSample.calendar(month)
        return APIClient.FriendCalendar(username: username, month: month, days: days, total: 0,
                                        prayers: sample.saysWhichPrayers ? days.mapValues { Prayer.allCases.prefix($0).map(\.rawValue) } : nil)
    }
}
#endif
