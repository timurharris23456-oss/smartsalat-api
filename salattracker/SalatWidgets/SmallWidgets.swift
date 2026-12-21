//
//  SmallWidgets.swift
//  SalatWidgets
//
//  The three small home-screen widgets: Next prayer, Streak, Today.
//

import WidgetKit
import SwiftUI

// MARK: - Shared bits

/// Formats a time like "5:02 PM" in the user's locale.
func clockString(_ date: Date) -> String {
    date.formatted(.dateTime.hour().minute())
}

/// Orange pill with a live, auto-updating countdown ("18 min").
struct CountdownPill: View {
    let time: Date
    var body: some View {
        Text(time, style: .relative)
            .font(Theme.monoNumber(.caption, .semibold))
            .foregroundStyle(W.orange)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(W.orange.opacity(0.15)))
            .widgetAccentable()
    }
}

// MARK: - 1. Next prayer

struct NextPrayerView: View {
    var entry: SalatEntry
    var body: some View {
        let next = entry.data.nextPrayer(after: entry.date)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if let next { PrayerIconTile(prayer: next.prayer, size: 30) }
                Spacer()
                Text(next?.prayer.arabicName ?? "")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(W.textSubtle)
            }
            Spacer(minLength: 6)
            Text("NEXT PRAYER")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1)
                .foregroundStyle(W.textSubtle)
            Text(next?.prayer.name ?? "—")
                .font(W.title(.title, .bold))
                .foregroundStyle(W.textPrimary)
                .widgetAccentable()
            if let next {
                Text(clockString(next.time))
                    .font(Theme.monoNumber(.subheadline, .medium))
                    .foregroundStyle(W.textPrimary)
                Spacer(minLength: 4)
                CountdownPill(time: next.time)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct NextPrayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextPrayerWidget", provider: SalatProvider()) { entry in
            NextPrayerView(entry: entry)
                .containerBackground(for: .widget) { W.background }
        }
        .configurationDisplayName("Next Prayer")
        .description("The next prayer with a live countdown.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 2. Streak

struct StreakView: View {
    var entry: SalatEntry
    var body: some View {
        VStack(spacing: 4) {
            FlameGlyph(size: 34).widgetAccentable()
            Text("\(entry.data.streak)")
                .font(Theme.monoNumber(size: 44, .bold, rounded: true))
                .foregroundStyle(W.textPrimary)
            Text("day streak")
                .font(Theme.font(.caption))
                .foregroundStyle(W.textSubtle)
            HStack(spacing: 6) {
                ForEach(Prayer.allCases) { prayer in
                    Circle()
                        .fill(entry.data.marked.contains(prayer) ? W.green : Color.white.opacity(0.18))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StreakWidget", provider: SalatProvider()) { entry in
            StreakView(entry: entry)
                .containerBackground(for: .widget) { W.background }
        }
        .configurationDisplayName("Streak")
        .description("Your prayer streak and today's five prayers.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 3. Today

struct TodayView: View {
    var entry: SalatEntry
    var body: some View {
        let next = entry.data.nextPrayer(after: entry.date)
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: CGFloat(entry.data.markedCount) / 5)
                    .stroke(W.orange, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
                VStack(spacing: 0) {
                    Text("\(entry.data.markedCount)/5")
                        .font(Theme.monoNumber(.title3, .bold))
                        .foregroundStyle(W.textPrimary)
                    Text("prayed")
                        .font(.system(size: 10))
                        .foregroundStyle(W.textSubtle)
                }
            }
            .frame(width: 84, height: 84)

            if let next {
                HStack(spacing: 5) {
                    PrayerIconTile(prayer: next.prayer, size: 18)
                    Text(next.prayer.name)
                        .font(Theme.font(.caption, .semibold))
                        .foregroundStyle(W.textPrimary)
                    Text(next.time, style: .relative)
                        .font(Theme.monoNumber(.caption2))
                        .foregroundStyle(W.textSubtle)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: SalatProvider()) { entry in
            TodayView(entry: entry)
                .containerBackground(for: .widget) { W.background }
        }
        .configurationDisplayName("Today")
        .description("Today's prayer progress and what's next.")
        .supportedFamilies([.systemSmall])
    }
}
