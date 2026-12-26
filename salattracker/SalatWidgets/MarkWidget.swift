//
//  MarkWidget.swift
//  SalatWidgets
//
//  Medium "Today" widget (#4): the next prayer and my streak over the five prayers. Each
//  prayer is a button that marks it in place, exactly like the app: today only, no future
//  prayers.
//

import AppIntents
import SwiftUI
import WidgetKit

struct MarkView: View {
    let entry: SalatEntry
    private var next: ScheduledPrayer? { entry.data.nextPrayer(after: entry.date) }

    var background: some View {
        WidgetSky(phase: entry.phase, stars: WidgetLook.todayStars)
    }

    var body: some View {
        WidgetCanvas(design: .mediumWidget) { unit in
            VStack(spacing: 0) {
                HStack(spacing: 8 * unit) {
                    if let next {
                        HStack(alignment: .firstTextBaseline, spacing: 8 * unit) {
                            Text(next.prayer.name)
                                .font(Theme.exactFont(size: 23 * unit, .bold))
                                .foregroundStyle(W.name)
                                .widgetAccentable()
                                .fixedSize()
                            Countdown(time: next.time)
                                .font(.system(size: 14 * unit, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .offset(y: 2 * unit)
                        .accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                    StreakPill(streak: entry.data.streak, unit: unit)
                }
                .frame(height: 26 * unit)
                .padding(.leading, 17.5 * unit)
                .padding(.trailing, 15 * unit)
                .padding(.top, 13 * unit)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    ForEach(Prayer.allCases) { prayer in
                        Button(intent: MarkPrayerIntent(prayer)) { column(prayer, unit) }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 11.5 * unit)
                .padding(.bottom, 25 * unit)
            }
        }
    }

    private func column(_ prayer: Prayer, _ unit: CGFloat) -> some View {
        let time = entry.data.todayTimes[prayer]
        return VStack(spacing: 0) {
            PrayerCircle(prayer: prayer, state: state(of: prayer), size: 42 * unit)
                .padding(.bottom, 7 * unit)
            Text(prayer.name)
                .font(.system(size: 12 * unit, weight: .bold))
                .foregroundStyle(.white)
            Text(trackerTime(time, in: .current).clock)
                .font(.system(size: 12 * unit, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.92))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("\(prayer.name), \(time.map(clockString) ?? "")")
        .accessibilityValue(state(of: prayer).spoken)
    }

    private func state(of prayer: Prayer) -> PrayerCircle.State {
        if entry.data.marked.contains(prayer) { return .prayed }
        if let next, next.prayer == prayer, !next.isTomorrow { return .next }
        return entry.data.hasArrived(prayer, at: entry.date) ? .open : .later
    }
}

/// One prayer of the day: green with a check, white for the next one, or see-through.
struct PrayerCircle: View {
    enum State {
        case prayed, next
        case open       // its time has come, but it isn't marked
        case later

        var spoken: String {
            switch self {
            case .prayed: "Prayed"
            case .next: "Next"
            case .open: "Not marked"
            case .later: "Later"
            }
        }
    }

    let prayer: Prayer
    let state: State
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        ZStack {
            switch state {
            case .prayed:
                PrayedMark(size: size)
            case .next:
                Circle().fill(.white.opacity(0.30)).padding(-3 * size / 42)
                if mode.isFlat {
                    Circle().overlay { icon(.black).blendMode(.destinationOut) }.compositingGroup()
                } else {
                    Circle().fill(.white)
                    icon(Color(hex: 0x3B2A7E))
                }
            case .open, .later:
                Circle().fill(.white.opacity(state == .open ? 0.22 : 0.15))
                Circle().strokeBorder(.white.opacity(state == .open ? 0.60 : 0.32), lineWidth: 1.2 * size / 42)
                icon(.white.opacity(state == .open ? 1 : 0.88))
            }
        }
        .frame(width: size, height: size)
    }

    private func icon(_ color: Color) -> some View {
        Image(systemName: trackerSymbol(for: prayer))
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(color)
    }
}

struct MarkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MarkWidget", provider: SalatProvider()) { entry in
            let view = MarkView(entry: entry)
            view.containerBackground(for: .widget) { view.background }
        }
        .configurationDisplayName("Today")
        .description("Mark your prayers right from the home screen.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}
