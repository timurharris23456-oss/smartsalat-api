//
//  FullDayWidget.swift
//  SalatWidgets
//
//  Large "Full day" widget (#6): header + streak, a "Next · <prayer> in Xm"
//  card with a progress bar, all five prayers with checks, and the ayah of the
//  day (the same one the app shows).
//

import WidgetKit
import SwiftUI

struct FullDayView: View {
    var entry: SalatEntry
    private var next: ScheduledPrayer? { entry.data.nextPrayer(after: entry.date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            nextCard
            prayerRows
            Spacer(minLength: 0)
            ayah
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 8) {
            logo
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            Text("SmartSalat").font(W.title(.title3, .bold)).foregroundStyle(W.textPrimary)
            Spacer()
            StreakPill(streak: entry.data.streak)
        }
    }

    /// The app icon, in a copy made for this size: widgets get little memory.
    @ViewBuilder
    private var logo: some View {
        if #available(iOS 18.0, *) {
            // On a tinted home screen iOS would make it a plain white square.
            Image("LogoIcon").resizable().widgetAccentedRenderingMode(.fullColor)
        } else {
            Image("LogoIcon").resizable()
        }
    }

    private var nextCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(next.map { "Next · \($0.prayer.name)" } ?? "All prayers done")
                    .font(Theme.font(.subheadline, .semibold))
                    .foregroundStyle(W.textPrimary)
                Spacer()
                if let next {
                    Text(next.time, style: .relative)
                        .font(Theme.monoNumber(.subheadline, .semibold))
                        .foregroundStyle(W.orange)
                }
            }
            ProgressBar(value: progressToNext)
                .frame(height: 6)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    private var prayerRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(Prayer.allCases.enumerated()), id: \.element) { index, prayer in
                HStack(spacing: 10) {
                    PrayerIconTile(prayer: prayer, size: 26)
                    Text(prayer.name).font(Theme.font(.subheadline, .medium)).foregroundStyle(W.textPrimary)
                    Text(prayer.arabicName).font(Theme.font(.caption)).foregroundStyle(W.textSubtle)
                    Spacer()
                    if let time = entry.data.todayTimes[prayer] {
                        Text(clockString(time)).font(Theme.monoNumber(.caption, .medium)).foregroundStyle(W.textSubtle)
                    }
                    Image(systemName: entry.data.marked.contains(prayer) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17))
                        .foregroundStyle(entry.data.marked.contains(prayer) ? W.green : Color.white.opacity(0.25))
                }
                .padding(.vertical, 4)
                if index < Prayer.allCases.count - 1 {
                    Rectangle().fill(W.hairline).frame(height: 1)
                }
            }
        }
    }

    private var ayah: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.data.ayah.arabic)
                .font(Theme.font(.subheadline))
                .foregroundStyle(W.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(entry.data.ayah.translation) · \(entry.data.ayah.reference)")
                .font(Theme.font(.caption2))
                .foregroundStyle(W.textSubtle)
                .lineLimit(2)
        }
        .padding(.top, 2)
    }

    /// Fraction of the way from the current prayer to the next, for the bar.
    private var progressToNext: Double {
        guard let next else { return 1 }
        let order: [Prayer] = [.fajr, .dhuhr, .asr, .maghrib, .isha]
        let previous = order.compactMap { entry.data.todayTimes[$0] }
            .filter { $0 <= entry.date }.max()
        guard let previous else { return 0 }
        let total = next.time.timeIntervalSince(previous)
        guard total > 0 else { return 0 }
        return min(1, max(0, entry.date.timeIntervalSince(previous) / total))
    }
}

struct ProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(W.orange).frame(width: max(4, geo.size.width * value))
            }
        }
    }
}

struct FullDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FullDayWidget", provider: SalatProvider()) { entry in
            FullDayView(entry: entry)
                .containerBackground(for: .widget) { W.background }
        }
        .configurationDisplayName("Full Day")
        .description("All five prayers, your next prayer, and the ayah of the day.")
        .supportedFamilies([.systemLarge])
    }
}
