//
//  SkyPreviewHarness.swift
//  salattracker
//
//  DEBUG-only. Renders the Salat Tracker body (SkyTrackerBody) and the real
//  History screen with sample data, so both can be inspected and screenshotted
//  without signing in. Wrapped in `#if DEBUG`, so it is not compiled into — or
//  reachable from — release builds.
//
//  Launch with `-SKY_PREVIEW 1`, plus optionally:
//    -SKY_STATE 0…5          which sky (see SkyPreviewSamples.all)
//    -SKY_HISTORY 1          open History straight away
//    -SKY_SCHEME light       History in the light appearance (default dark)
//    -SKY_FRIDAY 1           Friday wording (Jumu'ah)
//    -SKY_LEFT 1             the last sky starts with one prayer (Isha) left
//    -SKY_SECONDS 3605       the countdown starts with this many seconds left
//    -SKY_CALM 1             as with Reduce Motion on
//    -SKY_EMPTY 1            nothing marked yet, so the first mark raises the streak
//    -SKY_STREAK 42          the streak before today's first prayer
//    -SKY_CLOCK 1513         the time of day, instead of the sky's own
//
//  Marking works as in the app (on the sample day; nothing is saved), and the
//  gear moves on to the next sky.
//

#if DEBUG
import SwiftUI

struct SkyPreviewHarness: View {
    @State private var index = max(0, min(5, UserDefaults.standard.integer(forKey: "SKY_STATE")))
    @State private var selectedTab: AppTab = .tracker
    @State private var showHistory = UserDefaults.standard.bool(forKey: "SKY_HISTORY")
    @StateObject private var store = PrayerStore(sampleRecords: SkyPreviewSamples.records)
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var historyCovers = false
    /// What has been marked in each sky, once something has.
    @State private var marked: [Int: Set<Prayer>] = {
        if UserDefaults.standard.bool(forKey: "SKY_EMPTY") {
            return Dictionary(uniqueKeysWithValues: (0...5).map { ($0, []) })
        }
        return UserDefaults.standard.bool(forKey: "SKY_LEFT") ? [5: [.fajr, .dhuhr, .asr, .maghrib]] : [:]
    }()

    private var reduceMotion: Bool {
        systemReduceMotion || UserDefaults.standard.bool(forKey: "SKY_CALM")
    }

    private let samples = SkyPreviewSamples.all
    private let scheme: ColorScheme =
        UserDefaults.standard.string(forKey: "SKY_SCHEME") == "light" ? .light : .dark

    private var data: TrackerData {
        let sample = samples[index]
        var data = SkyPreviewSamples.data(now: SkyPreviewSamples.clock ?? sample.now,
                                          marked: marked[index] ?? sample.marked)
        data.streak = store.streak   // live, so a History fix shows up here
        return data
    }

    private func toggle(_ prayer: Prayer) {
        var set = marked[index] ?? samples[index].marked
        if set.remove(prayer) == nil { set.insert(prayer) }
        marked[index] = set
        // The streak is the real one, worked out from the sample records: today
        // counts while anything is marked.
        if store.record(for: Date()).countsForStreak == set.isEmpty { store.toggleFard(.fajr) }
    }

    var body: some View {
        SkyTrackerBody(
            data: data,
            reduceMotion: reduceMotion,
            isUncovered: !showHistory,
            holdsStreak: historyCovers,
            onToggleFard: toggle,
            onSettings: { index = (index + 1) % samples.count },   // the gear cycles skies here
            onHistory: { showHistory = true }
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FloatingTabBar(selectedTab: $selectedTab)
        }
        .onChange(of: showHistory) { _, isShowing in if isShowing { historyCovers = true } }
        .sheet(isPresented: $showHistory, onDismiss: { historyCovers = false }) {
            NavigationStack {
                HistoryView(store: store)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showHistory = false }
                        }
                    }
            }
            .preferredColorScheme(scheme)
        }
        .sensoryFeedback(.success, trigger: data.sky.phase == .allDone) { _, done in done }
        // Same rule as ContentView: the tracker is dark, its sheets follow the app.
        .preferredColorScheme(SkyTone.colorScheme)
    }
}

/// Fixed sample data for each of the six sky states.
enum SkyPreviewSamples {
    struct Case { let name: String; let now: Date; let marked: Set<Prayer> }

    /// The sample day is fixed, so its countdowns run from when the app opened.
    private static let opened = Date()
    private static let secondsLeft = UserDefaults.standard.object(forKey: "SKY_SECONDS")
        .map { _ in UserDefaults.standard.double(forKey: "SKY_SECONDS") }

    static let tz = TimeZone.current

    static var clock: Date? {
        let time = UserDefaults.standard.integer(forKey: "SKY_CLOCK")
        return time > 0 ? at(time / 100, time % 100) : nil
    }

    /// 46 days ending today. The day three days back has nothing marked, so the
    /// streak reads 3 until it is fixed in History, then 46.
    static var records: [String: DayRecord] {
        let all = Set(Prayer.allCases)
        var marks: [Int: Set<Prayer>] = [
            0: [.fajr], 1: all, 2: all.subtracting([.isha]), 3: [],
            6: [.fajr, .dhuhr], 11: all.subtracting([.fajr]),
        ]
        let streak = UserDefaults.standard.integer(forKey: "SKY_STREAK")
        if streak > 0 { marks = [streak + 1: []] }
        if UserDefaults.standard.bool(forKey: "SKY_EMPTY") { marks[0] = [] }
        var records: [String: DayRecord] = [:]
        for back in 0..<max(46, streak + 5) {
            guard let date = Calendar.current.date(byAdding: .day, value: -back, to: Date()) else { continue }
            records[PrayerStore.dayKey(for: date)] = DayRecord(fard: marks[back] ?? all)
        }
        return records
    }

    private static func at(_ hour: Int, _ minute: Int, dayOffset: Int = 0) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 20 + dayOffset
        c.hour = hour; c.minute = minute
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: c)!
    }

    static var times: [Prayer: Date] {
        [.fajr: at(6, 4), .dhuhr: at(12, 9), .asr: at(14, 34),
         .maghrib: at(16, 51), .isha: at(18, 11)]
    }
    static let sunrise = at(7, 15)
    static let tomorrowFajr = at(6, 10, dayOffset: 1)

    static func data(now: Date, marked: Set<Prayer>) -> TrackerData {
        let state = SkyModel.state(now: now, times: times, sunrise: sunrise,
                                   tomorrowFajr: tomorrowFajr, marked: marked)
        let sky = SkyState(phase: state.phase, mode: state.mode, prayer: state.prayer,
                           prayerTime: state.prayerTime,
                           countdownTo: state.countdownTo.map { opened + (secondsLeft ?? $0.timeIntervalSince(now)) },
                           tomorrowFajr: state.tomorrowFajr)
        let dateStyle = Date.FormatStyle(timeZone: tz).weekday(.wide).month(.abbreviated).day()
        return TrackerData(
            sky: sky, times: times, marked: marked, streak: 0,
            locationName: "New York", dateString: now.formatted(dateStyle),
            isFriday: UserDefaults.standard.bool(forKey: "SKY_FRIDAY"),
            now: now, timeZone: tz)
    }

    static let all: [Case] = [
        Case(name: "Fajr", now: at(5, 46), marked: []),
        Case(name: "Dhuhr", now: at(11, 40), marked: [.fajr]),
        Case(name: "Asr", now: at(14, 7), marked: [.fajr, .dhuhr]),
        Case(name: "Maghrib", now: at(16, 55), marked: [.fajr, .dhuhr, .asr]),
        Case(name: "Isha", now: at(17, 47), marked: [.fajr, .dhuhr, .asr, .maghrib]),
        Case(name: "AllDone", now: at(20, 30), marked: Set(Prayer.allCases)),
    ]
}

#Preview("Sky states") {
    SkyPreviewHarness()
}
#endif
