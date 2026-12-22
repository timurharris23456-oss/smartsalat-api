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
//

#if DEBUG
import SwiftUI

struct SkyPreviewHarness: View {
    @State private var index = max(0, min(5, UserDefaults.standard.integer(forKey: "SKY_STATE")))
    @State private var selectedTab: AppTab = .tracker
    @State private var showHistory = UserDefaults.standard.bool(forKey: "SKY_HISTORY")
    @StateObject private var store = PrayerStore(sampleRecords: SkyPreviewSamples.records)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let samples = SkyPreviewSamples.all
    private let scheme: ColorScheme =
        UserDefaults.standard.string(forKey: "SKY_SCHEME") == "light" ? .light : .dark

    private var data: TrackerData {
        var data = samples[index].data
        data.streak = store.streak   // live, so a History fix shows up here
        return data
    }

    var body: some View {
        SkyTrackerBody(
            data: data,
            reduceMotion: reduceMotion,
            appeared: true,
            onToggleFard: { _ in },
            onSettings: { index = (index + 1) % samples.count },   // the gear cycles skies here
            onHistory: { showHistory = true }
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FloatingTabBar(selectedTab: $selectedTab)
        }
        .sheet(isPresented: $showHistory) {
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
        // Same rule as ContentView: the tracker is dark, its sheets follow the app.
        .preferredColorScheme(SkyTone.colorScheme)
    }
}

/// Fixed sample data for each of the six sky states.
enum SkyPreviewSamples {
    struct Case { let name: String; let data: TrackerData }

    static let tz = TimeZone.current

    /// 46 days ending today. The day three days back has nothing marked, so the
    /// streak reads 3 until it is fixed in History, then 46.
    static var records: [String: DayRecord] {
        let all = Set(Prayer.allCases)
        let marks: [Int: Set<Prayer>] = [
            0: [.fajr], 1: all, 2: all.subtracting([.isha]), 3: [],
            6: [.fajr, .dhuhr], 11: all.subtracting([.fajr]),
        ]
        var records: [String: DayRecord] = [:]
        for back in 0..<46 {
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

    private static func sample(_ name: String, now: Date, marked: Set<Prayer>) -> Case {
        let state = SkyModel.state(now: now, times: times, sunrise: sunrise,
                                   tomorrowFajr: tomorrowFajr, marked: marked)
        // The sample day is fixed, so restart its countdown from the real clock.
        let sky = SkyState(phase: state.phase, mode: state.mode, prayer: state.prayer,
                           prayerTime: state.prayerTime,
                           countdownTo: state.countdownTo.map { Date() + $0.timeIntervalSince(now) },
                           tomorrowFajr: state.tomorrowFajr)
        let dateStyle = Date.FormatStyle(timeZone: tz).weekday(.wide).month(.abbreviated).day()
        let data = TrackerData(
            sky: sky, times: times, marked: marked, streak: 0,
            locationName: "New York", dateString: now.formatted(dateStyle),
            isFriday: UserDefaults.standard.bool(forKey: "SKY_FRIDAY"),
            now: now, timeZone: tz)
        return Case(name: name, data: data)
    }

    static let all: [Case] = [
        sample("Fajr", now: at(5, 46), marked: []),
        sample("Dhuhr", now: at(11, 40), marked: [.fajr]),
        sample("Asr", now: at(14, 7), marked: [.fajr, .dhuhr]),
        sample("Maghrib", now: at(16, 55), marked: [.fajr, .dhuhr, .asr]),
        sample("Isha", now: at(17, 47), marked: [.fajr, .dhuhr, .asr, .maghrib]),
        sample("AllDone", now: at(20, 30), marked: Set(Prayer.allCases)),
    ]
}

#Preview("Sky states") {
    SkyPreviewHarness()
}
#endif
