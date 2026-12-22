//
//  SalatProvider.swift
//  SalatWidgets
//
//  One timeline provider feeds every widget. Each entry carries the full
//  snapshot; the views render the slice they need. Entries are placed at each
//  remaining prayer time so "next prayer" flips exactly on time, plus midnight.
//

import WidgetKit
import SwiftUI

struct SalatEntry: TimelineEntry {
    let date: Date
    let data: WidgetData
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
        var entries = [SalatEntry(date: now, data: data)]
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        // From midnight on, show the new day instead of yesterday's checks.
        let nextDay = midnight.map { WidgetData.load(now: $0) }
        for boundary in WidgetSchedule.refreshDates(now: now, today: data.todayTimes,
                                                     tomorrowFajr: data.tomorrowFajr,
                                                     midnight: midnight) {
            let isNextDay = midnight.map { boundary >= $0 } ?? false
            entries.append(SalatEntry(date: boundary, data: isNextDay ? nextDay ?? data : data))
        }
        // Reload after the last boundary (tomorrow's Fajr) to recompute the new day.
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}
