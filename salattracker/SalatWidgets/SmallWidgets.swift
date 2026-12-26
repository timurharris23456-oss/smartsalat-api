//
//  SmallWidgets.swift
//  SalatWidgets
//
//  The three small home screen widgets: Next Prayer, Progress and Streak.
//

import SwiftUI
import WidgetKit

// MARK: - 1. Next prayer

struct NextPrayerView: View {
    let entry: SalatEntry
    private var next: ScheduledPrayer? { entry.data.nextPrayer(after: entry.date) }

    var background: some View {
        WidgetSky(phase: entry.phase, stars: WidgetLook.nextStars, cloud: .init(x: 0.70, y: 0.33))
    }

    var body: some View {
        WidgetCanvas(design: .smallWidget) { unit in
            let phase = entry.phase
            ZStack(alignment: .topTrailing) {
                WidgetSun(phase: phase, size: 25 * unit)
                    .padding(.top, (15.5 + WidgetSun.drop(phase)) * unit)
                    .padding(.trailing, 14 * unit)
                VStack(alignment: .leading, spacing: 0) {
                    Text(next?.isTomorrow == true ? "TOMORROW" : "NEXT")
                        .font(.system(size: 10.5 * unit, weight: .bold))
                        .tracking(1.1 * unit)
                        .foregroundStyle(.white.opacity(0.94))
                    Spacer(minLength: 0)
                    PrayerName(text: next?.prayer.name ?? "—", size: 33 * unit)
                    if let next {
                        Text(clockString(next.time, in: entry.data.timeZone))
                            .font(.system(size: 14.5 * unit, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.top, 3 * unit)
                        CountdownCapsule(time: next.time, now: entry.date, unit: unit)
                            .padding(.top, 9 * unit)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(14.5 * unit)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// A prayer's name in large El Messiri letters, without the font's tall line.
struct PrayerName: View {
    let text: String
    let size: CGFloat

    var body: some View {
        Text(text)
            .font(Theme.exactFont(size: size, .bold))
            .foregroundStyle(W.name)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            // Its line is much taller than its letters, and mustn't make them shrink.
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: size * Theme.capLift)
            .frame(height: size * 1.04)
            .widgetAccentable()
    }
}

struct NextPrayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextPrayerWidget", provider: SalatProvider()) { entry in
            let view = NextPrayerView(entry: entry)
            view.containerBackground(for: .widget) { view.background }
        }
        .configurationDisplayName("Next Prayer")
        .description("The next prayer with a live countdown.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

// MARK: - 2. Progress

struct ProgressRingView: View {
    let entry: SalatEntry
    private var next: ScheduledPrayer? { entry.data.nextPrayer(after: entry.date) }
    private var isDone: Bool { entry.data.markedCount == 5 }

    var background: some View {
        WidgetSky(phase: entry.phase, stars: WidgetLook.progressStars)
    }

    var body: some View {
        WidgetCanvas(design: .smallWidget) { unit in
            VStack(spacing: 0) {
                ZStack {
                    PrayerRing(prayed: entry.data.marked, radius: 41.8 * unit, line: 7.4 * unit,
                               color: W.greenLight, rest: .white.opacity(0.22), space: 3.6 * unit)
                        .widgetAccentable()
                    if isDone {
                        CheckTick().stroke(W.greenLight, style: StrokeStyle(lineWidth: 4.4 * unit, lineCap: .round,
                                                                       lineJoin: .round))
                            .frame(width: 44 * unit, height: 44 * unit)
                            .widgetAccentable()
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text("\(entry.data.markedCount)").font(.system(size: 28 * unit, weight: .bold))
                                .foregroundStyle(.white)
                            Text("/5").font(.system(size: 16.5 * unit, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
                .frame(width: 91 * unit, height: 91 * unit)
                .padding(.top, 13.5 * unit)
                .accessibilityElement()
                .accessibilityLabel("\(entry.data.markedCount) of 5 prayed today")
                caption(unit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 10 * unit)
                    .padding(.bottom, 6 * unit)
            }
        }
    }

    @ViewBuilder
    private func caption(_ unit: CGFloat) -> some View {
        if isDone {
            Text("All 5 prayed")
                .font(.system(size: 13 * unit, weight: .bold))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
        } else if let next {
            let name = Text(next.prayer.name).font(.system(size: 13 * unit, weight: .bold)).foregroundStyle(.white)
            let left = Countdown(time: next.time, now: entry.date)
                .font(.system(size: 13 * unit, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
            // An hour or more gets a line of its own, or the letters would be tiny.
            Group {
                if next.time.timeIntervalSince(entry.date) <= WidgetSchedule.shortCountdown {
                    HStack(spacing: 3.5 * unit) { name; left }
                } else {
                    VStack(spacing: 0) { name; left }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
        }
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: SalatProvider()) { entry in
            let view = ProgressRingView(entry: entry)
            view.containerBackground(for: .widget) { view.background }
        }
        .configurationDisplayName("Progress")
        .description("Today's prayer progress and what's next.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

// MARK: - 3. Streak

struct StreakView: View {
    let entry: SalatEntry
    private var mine: MyStreak { entry.data.mine }

    var background: some View {
        WidgetRankSky(look: .of(entry.data.mine), stars: WidgetLook.streakStars,
                      light: .init(x: 0.28, y: 0.30))
    }

    var body: some View {
        WidgetCanvas(design: .smallWidget) { unit in
            ZStack(alignment: .top) {
                HStack(alignment: .top, spacing: 0) {
                    WidgetPicture(name: mine.isLit ? mine.rank.flame : "flame_out", size: 75 * unit)
                        .background { if mine.isLit { halo(unit) } }
                        .frame(width: 48 * unit, height: 66 * unit)
                        .offset(y: 4 * unit)
                        .padding(.top, 13 * unit)
                    VStack(alignment: .trailing, spacing: -2 * unit) {
                        Text(StreakWords.number(mine.streak))
                            .font(.system(size: 44 * unit, weight: .heavy))
                            .kerning(-0.8 * unit)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(.white.opacity(mine.isLit ? 1 : 0.84))
                            .frame(height: 48 * unit)
                        Text(mine.streak == 1 ? "day" : "days")
                            .font(.system(size: 12.5 * unit, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 7 * unit)
                    .padding(.top, 21 * unit)
                }
                .padding(.leading, 19 * unit)
                .padding(.trailing, 16 * unit)
                VStack(alignment: .leading, spacing: 1.5 * unit) {
                    Text(mine.widgetLine)
                        .font(.system(size: 12.5 * unit, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    HStack(spacing: 8 * unit) {
                        StreakBar(mine: mine).frame(height: 6.6 * unit)
                        RankBadge(rank: mine.widgetBadge, size: 19 * unit)
                    }
                }
                .padding(.horizontal, 14 * unit)
                .padding(.bottom, 8 * unit)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .accessibilityElement()
            .accessibilityLabel(mine.spoken)
        }
    }
}

extension StreakView {
    /// The light right around the flame.
    private func halo(_ unit: CGFloat) -> some View {
        let glow = StreakLook.of(mine.rank).glow.color
        return Circle()
            .fill(RadialGradient(colors: [glow.opacity(0.62), glow.opacity(0.22), glow.opacity(0)], center: .center,
                                 startRadius: 8 * unit, endRadius: 46 * unit))
            .frame(width: 92 * unit, height: 92 * unit)
            .offset(y: 7 * unit)
    }
}

/// How far it is to the next rank.
private struct StreakBar: View {
    let mine: MyStreak

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.20))
                if mine.ring > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(geo.size.height, geo.size.width * mine.ring))
                        .widgetAccentable()
                }
            }
        }
    }

    private var colors: [Color] {
        guard mine.isLit else { return [Color(hex: 0xA9A6D8), Color(hex: 0xC6C3E8)] }
        let glow = StreakLook.of(mine.rank).glow
        return [glow.color, glow.mixed(0.62, .white).color]
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StreakWidget", provider: SalatProvider()) { entry in
            let view = StreakView(entry: entry)
            view.containerBackground(for: .widget) { view.background }
        }
        .configurationDisplayName("Streak")
        .description("Your prayer streak, your rank and the way to the next one.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}
