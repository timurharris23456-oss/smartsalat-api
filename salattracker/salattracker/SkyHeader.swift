//
//  SkyHeader.swift
//  salattracker
//
//  Presentational pieces of the redesigned Salat Tracker tab: the hero that
//  sits over the sky, the row of five prayer bubbles, and the compact list row.
//  All are driven by plain values + closures so ContentView wires them to the
//  store. The tracker tab reads as a dark, sky-lit screen regardless of the
//  app's light/dark setting, so these use fixed light-on-dark colors.
//

import SwiftUI

/// Fixed palette for the sky-lit tracker surface (independent of appearance).
enum SkyTone {
    static let page = Color(hex: 0x0E0B08)          // dark page under the sky
    static let text = Color(hex: 0xF7F1E8)
    static let subtle = Color(hex: 0xB9AEA0)
    static let orange = Color(hex: 0xF7A21B)
    static let green = Color(hex: 0x37C85A)
    static let rowFill = Color.white.opacity(0.055)
    static let glass = Color.white.opacity(0.14)
    static let hairline = Color.white.opacity(0.10)
}

// MARK: - Live countdown

/// A self-ticking "mm:ss" (or "h:mm:ss") countdown to `to`.
struct LiveCountdown: View {
    let to: Date?

    var body: some View {
        let now = Date()
        if let to, to > now {
            Text(timerInterval: now...to, countsDown: true,
                 showsHours: to.timeIntervalSince(now) >= 3600)
                .monospacedDigit()
        } else {
            Text("now")
        }
    }
}

// MARK: - Hero

struct SkyHeroView: View {
    let state: SkyState
    let timeZone: TimeZone
    var isFriday: Bool = false

    var body: some View {
        VStack(spacing: 10) {
            Text(label)
                .font(Theme.font(.caption, .semibold))
                .tracking(2.5)
                .foregroundStyle(SkyTone.text.opacity(0.75))

            if state.mode == .allDone {
                Text("All 5 prayed")
                    .font(Theme.font(size: 46, .bold))
                    .foregroundStyle(nameGradient)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            } else if let prayer = state.prayer {
                Text(prayer.displayName(friday: isFriday))
                    .font(Theme.font(size: 52, .bold))
                    .foregroundStyle(nameGradient)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(prayer.displayArabicName(friday: isFriday))
                    .font(Theme.font(.title3))
                    .foregroundStyle(SkyTone.text.opacity(0.85))
            }

            pills
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11yLabel)
    }

    private var label: String {
        switch state.mode {
        case .next: "NEXT PRAYER"
        case .current: "TIME FOR"
        case .allDone: "TODAY"
        }
    }

    @ViewBuilder
    private var pills: some View {
        if state.mode == .allDone {
            glassPill {
                Text("🔥")
                if let fajr = state.tomorrowFajr {
                    Text("Fajr tomorrow · \(timeString(fajr))")
                } else {
                    Text("Fajr tomorrow")
                }
            }
        } else {
            HStack(spacing: 10) {
                glassPill {
                    Image(systemName: "clock")
                    Text(timeString(state.prayerTime))
                }
                glassPill {
                    Image(systemName: "hourglass")
                    Text(state.mode == .current ? "ends " : "in ")
                        .foregroundStyle(SkyTone.subtle)
                    LiveCountdown(to: state.countdownTo)
                }
            }
        }
    }

    private func glassPill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 6) { content() }
            .font(Theme.monoNumber(.subheadline, .medium))
            .foregroundStyle(SkyTone.text)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(SkyTone.glass, lineWidth: 1))
    }

    private var nameGradient: LinearGradient {
        LinearGradient(colors: [.white, Color(hex: 0xFFE9C7)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func timeString(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        return date.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
    }

    private var a11yLabel: String {
        switch state.mode {
        case .allDone:
            return "All five prayers done today"
        case .next:
            return "Next prayer, \(state.prayer?.name ?? ""), at \(timeString(state.prayerTime))"
        case .current:
            return "Time for \(state.prayer?.name ?? "")"
        }
    }
}

// MARK: - Prayer bubble

enum BubbleState { case prayed, featured, upcoming }

struct PrayerBubble: View {
    let prayer: Prayer
    let state: BubbleState
    let time: Date?
    let timeZone: TimeZone
    let canMark: Bool
    var isFriday: Bool = false
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ZStack {
                    circle
                    symbol
                }
                .frame(width: 46, height: 46)

                Text(prayer.shortDisplayName(friday: isFriday))
                    .font(Theme.font(.caption2, .medium))
                    .foregroundStyle(state == .featured ? SkyTone.text : SkyTone.subtle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(timeString)
                    .font(Theme.monoNumber(size: 10, .medium))
                    .foregroundStyle(SkyTone.subtle.opacity(0.9))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!canMark)
        .accessibilityLabel("\(prayer.name), \(a11yState)")
        .accessibilityHint(canMark ? "Double tap to \(state == .prayed ? "unmark" : "mark")" : "")
    }

    @ViewBuilder
    private var circle: some View {
        switch state {
        case .prayed:
            Circle().fill(SkyTone.green)
                .shadow(color: SkyTone.green.opacity(0.5), radius: 6)
        case .featured:
            Circle().fill(.white)
                .shadow(color: .white.opacity(0.6), radius: 10)
        case .upcoming:
            Circle().fill(SkyTone.glass)
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
        }
    }

    @ViewBuilder
    private var symbol: some View {
        switch state {
        case .prayed:
            Image(systemName: "checkmark")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
        case .featured:
            Image(systemName: prayer.symbolName)
                .font(.system(size: 20))
                .foregroundStyle(SkyTone.orange)
        case .upcoming:
            Image(systemName: prayer.symbolName)
                .font(.system(size: 18))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var timeString: String {
        guard let time else { return "--:--" }
        return time.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
    }

    private var a11yState: String {
        switch state {
        case .prayed: "prayed"
        case .featured: "next"
        case .upcoming: canMark ? "not prayed" : "upcoming"
        }
    }
}

// MARK: - Compact list row

struct TrackerPrayerRow: View {
    let prayer: Prayer
    let time: Date?
    let timeZone: TimeZone
    /// Highlighted as the featured prayer; `highlightLabel` is "NEXT" or "NOW".
    let highlighted: Bool
    let highlightLabel: String
    let countdownTo: Date?
    let hasArrived: Bool
    let done: Bool
    var isFriday: Bool = false
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 13) {
            iconTile
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(prayer.displayName(friday: isFriday))
                        .font(Theme.font(.headline))
                        .foregroundStyle(SkyTone.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(prayer.displayArabicName(friday: isFriday))
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(SkyTone.subtle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                if highlighted {
                    HStack(spacing: 4) {
                        Text("\(highlightLabel) ·")
                        Text("in ")
                        LiveCountdown(to: countdownTo)
                    }
                    .font(Theme.monoNumber(.caption2, .semibold))
                    .foregroundStyle(SkyTone.orange)
                }
            }
            Spacer(minLength: 6)
            time_
            check
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(SkyTone.rowFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(highlighted ? SkyTone.orange.opacity(0.9) : .clear, lineWidth: 1.5)
        )
        .shadow(color: highlighted ? SkyTone.orange.opacity(0.35) : .clear, radius: 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(prayer.name), \(timeAccessible)\(done ? ", prayed" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(hasArrived ? "Double tap to \(done ? "unmark" : "mark")" : "Not yet time")
        .contentShape(Rectangle())
        .onTapGesture { if hasArrived { onToggle() } }
    }

    private var iconTile: some View {
        Image(systemName: prayer.symbolName)
            .font(.system(size: 17))
            .foregroundStyle(.white)
            .frame(width: 42, height: 42)
            .background(iconGradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .saturation(hasArrived ? 1 : 0.5)
            .opacity(hasArrived ? 1 : 0.8)
    }

    private var time_: some View {
        let parts = timeParts
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(parts.0)
                .font(Theme.monoNumber(.callout, .semibold))
                .foregroundStyle(hasArrived ? SkyTone.text : SkyTone.subtle)
            if !parts.1.isEmpty {
                Text(parts.1)
                    .font(Theme.monoNumber(size: 10, .semibold))
                    .foregroundStyle(SkyTone.subtle)
            }
        }
    }

    @ViewBuilder
    private var check: some View {
        if done {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(SkyTone.green)
        } else if highlighted {
            Image(systemName: "circle")
                .font(.system(size: 26))
                .foregroundStyle(SkyTone.orange)
        } else {
            Image(systemName: "circle")
                .font(.system(size: 26))
                .foregroundStyle(.white.opacity(hasArrived ? 0.35 : 0.18))
        }
    }

    private var timeParts: (String, String) {
        guard let time else { return ("--:--", "") }
        let s = time.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
        if let r = s.range(of: " ", options: .backwards) {
            return (String(s[..<r.lowerBound]), String(s[r.upperBound...]))
        }
        return (s, "")
    }

    private var timeAccessible: String {
        guard let time else { return "time unknown" }
        return time.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
    }

    /// The same per-prayer gradient the app has always used for prayer icons.
    private var iconGradient: LinearGradient {
        let colors: [Color] = switch prayer {
        case .fajr: [Color(hex: 0x6366F1), Color(hex: 0xF59E0B)]
        case .dhuhr: [Color(hex: 0xFBBF24), Color(hex: 0xF97316)]
        case .asr: [Color(hex: 0xFB923C), Color(hex: 0xEF4444)]
        case .maghrib: [Color(hex: 0xF472B6), Color(hex: 0x7C3AED)]
        case .isha: [Color(hex: 0x4F46E5), Color(hex: 0x1E1B4B)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
