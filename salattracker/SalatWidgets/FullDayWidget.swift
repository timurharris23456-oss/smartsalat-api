//
//  FullDayWidget.swift
//  SalatWidgets
//
//  Large "Full Day" widget (#6): logo and streak, the next prayer under the sky, and all
//  five prayers. Tapping a circle marks its prayer, like in the Today widget.
//

import AppIntents
import SwiftUI
import WidgetKit

struct FullDayView: View {
    let entry: SalatEntry
    @Environment(\.widgetRenderingMode) private var mode
    private var next: ScheduledPrayer? { entry.data.nextPrayer(after: entry.date) }

    var background: some View {
        WidgetSky(phase: entry.phase, stars: WidgetLook.fullDayStars, cloud: .init(x: 0.74, y: 0.27),
                  cloudWidth: 0.6, depth: 0.52)
    }

    var body: some View {
        WidgetCanvas(design: .largeWidget) { unit in
            let phase = entry.phase
            ZStack(alignment: .topTrailing) {
                WidgetSun(phase: phase, size: 37 * unit)
                    .padding(.top, (53 + WidgetSun.drop(phase)) * unit)
                    .padding(.trailing, 35 * unit)
                VStack(alignment: .leading, spacing: 0) {
                    header(unit)
                        .padding(.leading, 17 * unit)
                        .padding(.trailing, 14.5 * unit)
                        .padding(.top, 13 * unit)
                    nextPrayer(unit)
                        .padding(.leading, 17.5 * unit)
                        .padding(.top, 7 * unit)
                    VStack(spacing: 4.5 * unit) {
                        ForEach(Prayer.allCases) { row($0, unit) }
                    }
                    .padding(.horizontal, 11.5 * unit)
                    .padding(.top, 16.5 * unit)
                    .padding(.bottom, 11.5 * unit)
                }
            }
        }
    }

    private func header(_ unit: CGFloat) -> some View {
        HStack(spacing: 9 * unit) {
            WidgetPicture(name: "LogoMark", size: 26 * unit)
            Text("SmartSalat")
                .font(Theme.exactFont(size: 17.3 * unit, .bold))
                .foregroundStyle(.white)
                .offset(y: 1.5 * unit)
            Spacer(minLength: 0)
            StreakPill(streak: entry.data.streak, unit: unit)
        }
        .frame(height: 26 * unit)
    }

    private func nextPrayer(_ unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PrayerName(text: next?.prayer.name ?? "—", size: 37 * unit)
            HStack(spacing: 10 * unit) {
                if let next {
                    Text(clockString(next.time, in: entry.data.timeZone))
                        .font(.system(size: 15 * unit, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .fixedSize()
                    CountdownCapsule(time: next.time, now: entry.date, unit: unit)
                }
            }
            .frame(height: 22 * unit)
            .padding(.top, 7 * unit)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The five prayers

    private func row(_ prayer: Prayer, _ unit: CGFloat) -> some View {
        let isDone = entry.data.marked.contains(prayer)
        let isNext = next?.prayer == prayer && next?.isTomorrow == false
        let time = trackerTime(entry.data.todayTimes[prayer], in: entry.data.timeZone)
        return HStack(spacing: 0) {
            HStack(spacing: 0) {
                PrayerTile(prayer: prayer, size: 26 * unit)
                    .padding(.trailing, 9.5 * unit)
                Text(prayer.name)
                    .font(.system(size: 15.5 * unit, weight: .bold))
                    .foregroundStyle(.white)
                Text(prayer.arabicName)
                    .font(Theme.exactFont(size: 14 * unit))
                    .foregroundStyle(.white.opacity(mode.isFlat ? 0.85 : 0.62))
                    .padding(.leading, 7 * unit)
                    .accessibilityHidden(true)
                Spacer(minLength: 4 * unit)
                HStack(alignment: .firstTextBaseline, spacing: 2 * unit) {
                    Text(time.clock).font(.system(size: 15.5 * unit, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text(time.period).font(.system(size: 10.5 * unit, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .accessibilityElement(children: .combine)
            // The finger gets the whole end of the row, not only the small circle.
            Button(intent: MarkPrayerIntent(prayer)) {
                circle(isDone: isDone, isNext: isNext, unit)
                    .padding(.leading, 9 * unit)
                    .padding(.trailing, 9 * unit)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(prayer.name)
            .accessibilityValue(isDone ? "Prayed" : "Not marked")
        }
        .lineLimit(1)
        .padding(.leading, 6.5 * unit)
        .frame(maxHeight: .infinity)
        .background { background(isNext: isNext, unit) }
    }

    @ViewBuilder
    private func circle(isDone: Bool, isNext: Bool, _ unit: CGFloat) -> some View {
        let size = 24 * unit
        if isDone {
            PrayedMark(size: size)
        } else {
            Circle()
                .strokeBorder(isNext ? StreakTone.goldText : .white.opacity(0.42), lineWidth: 2 * unit)
                .frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private func background(isNext: Bool, _ unit: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13 * unit, style: .continuous)
        if isNext {
            shape.fill(LinearGradient(colors: [Color(hex: 0xE09A2A).opacity(0.30), Color(hex: 0xE09A2A).opacity(0.14)],
                                      startPoint: .leading, endPoint: .trailing))
            shape.strokeBorder(Color(hex: 0xF0AE3C), lineWidth: 1.3 * unit).widgetAccentable()
        } else {
            shape.fill(.white.opacity(0.10))
        }
    }
}

/// A prayer's icon on its own colours, as in the Salat Tracker.
private struct PrayerTile: View {
    let prayer: Prayer
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Image(systemName: trackerSymbol(for: prayer))
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(mode.isFlat ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(trackerGradient(for: prayer)),
                        in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct FullDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FullDayWidget", provider: SalatProvider()) { entry in
            let view = FullDayView(entry: entry)
            view.containerBackground(for: .widget) { view.background }
        }
        .configurationDisplayName("Full Day")
        .description("All five prayers, your next prayer and your streak.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Ayah

/// The ayah of the day (`WidgetData.ayah`). No widget shows it at the moment; it is kept
/// for later.
struct AyahView: View {
    let ayah: Ayah

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ayah.arabic)
                .font(Theme.font(.subheadline))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(ayah.translation) · \(ayah.reference)")
                .font(Theme.font(.caption2))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(2)
        }
    }
}
