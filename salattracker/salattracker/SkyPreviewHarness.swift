//
//  SkyPreviewHarness.swift
//  salattracker
//
//  DEBUG-only. Renders the Salat Tracker body (SkyTrackerBody) with fixed sample
//  data so the sky header can be inspected and screenshotted without signing in.
//  Wrapped in `#if DEBUG`, so it is not compiled into — or reachable from —
//  release builds. Launch with `-SKY_PREVIEW 1` (and optional `-SKY_STATE 0…5`).
//

#if DEBUG
import SwiftUI

struct SkyPreviewHarness: View {
    /// Initial state index comes from the `-SKY_STATE` launch argument.
    @State private var index = max(0, min(5, UserDefaults.standard.integer(forKey: "SKY_STATE")))
    @State private var selectedTab: AppTab = .tracker

    private let samples = SkyPreviewSamples.all

    var body: some View {
        SkyTrackerBody(
            data: samples[index].data,
            reduceMotion: false,
            appeared: true,
            onToggleFard: { _ in },
            onSettings: {},
            onHistory: {}
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FloatingTabBar(selectedTab: $selectedTab)
        }
        // Invisible full-width strip at the very bottom edge to cycle states
        // interactively; it sits under the home indicator and stays out of shot.
        .overlay(alignment: .bottom) {
            Color.white.opacity(0.0001)
                .frame(height: 6)
                .contentShape(Rectangle())
                .onTapGesture { index = (index + 1) % samples.count }
        }
        .preferredColorScheme(.dark)
    }
}

/// Fixed sample data for each of the six sky states.
enum SkyPreviewSamples {
    struct Case { let name: String; let data: TrackerData }

    static let tz = TimeZone.current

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
        let sky = SkyModel.state(now: now, times: times, sunrise: sunrise,
                                 tomorrowFajr: tomorrowFajr, marked: marked)
        let dateStyle = Date.FormatStyle(timeZone: tz).weekday(.wide).month(.abbreviated).day()
        let data = TrackerData(
            sky: sky, times: times, marked: marked, streak: 43,
            locationName: "New York", dateString: now.formatted(dateStyle),
            isFriday: false, now: now, timeZone: tz)
        return Case(name: name, data: data)
    }

    static var all: [Case] {
        [
            sample("Fajr", now: at(5, 30), marked: []),
            sample("Dhuhr", now: at(10, 0), marked: [.fajr]),
            sample("Asr", now: at(13, 0), marked: [.fajr, .dhuhr]),
            sample("Maghrib", now: at(16, 55), marked: [.fajr, .dhuhr, .asr]),
            sample("Isha", now: at(17, 55), marked: [.fajr, .dhuhr, .asr, .maghrib]),
            sample("AllDone", now: at(20, 30), marked: Set(Prayer.allCases)),
        ]
    }
}

#Preview("Sky states") {
    SkyPreviewHarness()
}
#endif
