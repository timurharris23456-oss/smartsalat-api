//
//  LockScreenWidgets.swift
//  SalatWidgets
//
//  Lock-screen accessory widgets (#7–10). Monochrome: no colour or emoji, since
//  iOS desaturates them. widgetAccentable lets tinted lock screens colour them.
//

import WidgetKit
import SwiftUI

// MARK: - 7. Circular streak

struct LockStreakView: View {
    var entry: SalatEntry
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Circle().stroke(.white.opacity(0.35), lineWidth: 3).padding(1)
            VStack(spacing: -2) {
                Image(systemName: "flame.fill").font(.system(size: 11))
                Text("\(entry.data.streak)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
            }
        }
        .widgetAccentable()
    }
}

struct LockStreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockStreakWidget", provider: SalatProvider()) { entry in
            LockStreakView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Streak")
        .description("Your prayer streak on the Lock Screen.")
        .supportedFamilies([.accessoryCircular])
    }
}

// MARK: - 8. Rectangular next prayer

struct LockNextPrayerView: View {
    var entry: SalatEntry
    var body: some View {
        let next = entry.data.nextPrayer(after: entry.date)
        VStack(alignment: .leading, spacing: 1) {
            Text("NEXT PRAYER").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            Text(next?.prayer.name ?? "—").font(.headline).widgetAccentable()
            if let next {
                HStack(spacing: 4) {
                    Text(clockString(next.time, in: entry.data.timeZone))
                    Text(next.time, style: .relative)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct LockNextPrayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockNextPrayerWidget", provider: SalatProvider()) { entry in
            LockNextPrayerView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Next Prayer")
        .description("The next prayer and countdown on the Lock Screen.")
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - 9. Inline streak + next prayer

struct LockInlineView: View {
    var entry: SalatEntry
    var body: some View {
        let next = entry.data.nextPrayer(after: entry.date)
        if let next {
            Label("\(entry.data.streak) · \(next.prayer.name) \(clockString(next.time, in: entry.data.timeZone))",
                  systemImage: "flame.fill")
        } else {
            Label("\(entry.data.streak) day streak", systemImage: "flame.fill")
        }
    }
}

struct LockInlineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockInlineWidget", provider: SalatProvider()) { entry in
            LockInlineView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Streak · Next")
        .description("Streak and next prayer in one line.")
        .supportedFamilies([.accessoryInline])
    }
}

// MARK: - 10. Circular today's count

struct LockTodayView: View {
    var entry: SalatEntry
    var body: some View {
        Gauge(value: Double(entry.data.markedCount), in: 0...5) {
            Text("TODAY")
        } currentValueLabel: {
            Text("\(entry.data.markedCount)/5")
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }
}

struct LockTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockTodayWidget", provider: SalatProvider()) { entry in
            LockTodayView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Today")
        .description("Today's prayer count on the Lock Screen.")
        .supportedFamilies([.accessoryCircular])
    }
}
