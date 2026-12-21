//
//  MarkWidget.swift
//  SalatWidgets
//
//  Medium "tap to mark" widget (#4). Each prayer column is a button that marks
//  the prayer in place, exactly like the app — today only, no future prayers.
//

import WidgetKit
import SwiftUI
import AppIntents

struct MarkView: View {
    var entry: SalatEntry
    private var current: Prayer? { entry.data.currentPrayer(at: entry.date) }
    private var next: ScheduledPrayer? { entry.data.nextPrayer(after: entry.date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Today")
                    .font(W.title(.headline, .bold))
                    .foregroundStyle(W.textPrimary)
                Spacer()
                StreakPill(streak: entry.data.streak)
            }

            HStack(spacing: 0) {
                ForEach(Prayer.allCases) { prayer in
                    column(prayer)
                        .frame(maxWidth: .infinity)
                }
            }

            Text(footer)
                .font(Theme.font(.caption2))
                .foregroundStyle(W.textSubtle)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func column(_ prayer: Prayer) -> some View {
        let marked = entry.data.marked.contains(prayer)
        let isCurrent = current == prayer
        let isFuture = (entry.data.todayTimes[prayer].map { $0 > entry.date }) ?? false
        let content = VStack(spacing: 6) {
            PrayerIconTile(prayer: prayer, size: 30)
            Text(prayer.name)
                .font(Theme.font(.caption2, .medium))
                .foregroundStyle(isCurrent ? W.orange : W.textSubtle)
            checkCircle(marked: marked, isCurrent: isCurrent)
        }
        .opacity(isFuture && !marked ? 0.4 : 1)
        .padding(.vertical, 4)
        .contentShape(Rectangle())

        if #available(iOS 17.0, *) {
            Button(intent: MarkPrayerIntent(prayer)) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    private func checkCircle(marked: Bool, isCurrent: Bool) -> some View {
        ZStack {
            Circle()
                .fill(marked ? W.green : Color.white.opacity(0.06))
                .frame(width: 24, height: 24)
            Circle()
                .stroke(isCurrent ? W.orange : (marked ? Color.clear : Color.white.opacity(0.22)),
                        lineWidth: 2)
                .frame(width: 24, height: 24)
            if marked {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
    }

    private var footer: String {
        if let next {
            let mins = max(0, Int(next.time.timeIntervalSince(entry.date) / 60))
            if mins < 60 { return "Tap a circle to mark it · \(next.prayer.name) in \(mins)m" }
        }
        return "Tap a circle to mark it"
    }
}

/// Small "🔥 43" pill used in the medium widgets' top-right.
struct StreakPill: View {
    let streak: Int
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill").font(.system(size: 11)).foregroundStyle(W.orange)
            Text("\(streak)").font(Theme.monoNumber(.caption, .bold)).foregroundStyle(W.textPrimary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(W.orange.opacity(0.14)))
    }
}

struct MarkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MarkWidget", provider: SalatProvider()) { entry in
            MarkView(entry: entry)
                .containerBackground(for: .widget) { W.background }
        }
        .configurationDisplayName("Tap to Mark")
        .description("Mark your prayers right from the home screen.")
        .supportedFamilies([.systemMedium])
    }
}
