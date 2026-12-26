//
//  SalatProvider.swift
//  SalatWidgets
//
//  One timeline provider feeds every widget. Each entry carries the full
//  snapshot; the views render the slice they need. Entries are placed wherever
//  something changes (see WidgetSchedule.refreshDates), so "next prayer", the sky
//  and the checks flip exactly on time.
//

import WidgetKit
import SwiftUI

struct SalatEntry: TimelineEntry {
    let date: Date
    let data: WidgetData

    /// The sky of the Salat Tracker at this moment.
    var phase: SkyPhase { data.sky(at: date) }
}

struct SalatProvider: TimelineProvider {
    func placeholder(in context: Context) -> SalatEntry {
        SalatEntry(date: Date(), data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SalatEntry) -> Void) {
        let data = context.isPreview ? .placeholder : WidgetData.load()
        completion(SalatEntry(date: Date(), data: data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SalatEntry>) -> Void) {
        let now = Date()
        let data = WidgetData.load(now: now)
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        // From midnight on, show the new day instead of yesterday's checks.
        let nextDay = midnight.map { WidgetData.load(now: $0) }
        let days = [data, nextDay].compactMap { $0 }.map {
            WidgetSchedule.Day(times: $0.todayTimes, sunrise: $0.sunrise)
        }
        let later = WidgetSchedule.refreshDates(now: now, days: days, midnight: midnight).map { date in
            SalatEntry(date: date, data: midnight.map { date >= $0 } == true ? nextDay ?? data : data)
        }
        // Tomorrow's Fajr is when the new day gets a fresh timeline. The rest of that day is
        // only there in case iOS is late.
        completion(Timeline(entries: [SalatEntry(date: now, data: data)] + later,
                            policy: data.tomorrowFajr.map { .after($0) } ?? .atEnd))
    }
}
