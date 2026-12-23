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
    /// The tracker is always a dark screen, so its status bar, glass and tab bar
    /// must be the dark variants even while the rest of the app is light.
    static let colorScheme = ColorScheme.dark
    /// Largest text size the packed header and tab bar can lay out in full.
    static let largestType = DynamicTypeSize.accessibility1
    static let page = Color(hex: 0x0E0B08)          // dark page under the sky
    static let text = Color(hex: 0xF7F1E8)
    static let subtle = Color(hex: 0xB9AEA0)
    static let orange = Color(hex: 0xF7A21B)
    static let green = Color(hex: 0x37C85A)
    static let greenLight = Color(hex: 0x52DB74)
    static let onGreen = Color(hex: 0x08240F)       // the check on green
    static let rowFill = Color.white.opacity(0.07)
    static let glass = Color.white.opacity(0.16)
    static let hairline = Color.white.opacity(0.10)
}

/// Tracker-only icon tweaks. Asr gets a lower sun over a horizon so it reads
/// differently from Dhuhr's full sun. Prayer.symbolName is left untouched so the
/// widgets and notifications keep their icons.
func trackerSymbol(for prayer: Prayer) -> String {
    prayer == .asr ? "sun.horizon.fill" : prayer.symbolName
}

// MARK: - Live countdown

/// A prayer time as shown on the tracker, split so AM/PM can be drawn smaller.
/// (The separator is a narrow no-break space on current iOS, so match any space.)
func trackerTime(_ time: Date?, in timeZone: TimeZone) -> (clock: String, period: String) {
    guard let time else { return ("--:--", "") }
    let text = time.formatted(
        Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
    guard let space = text.lastIndex(where: \.isWhitespace) else { return (text, "") }
    let period = text[text.index(after: space)...]
    // Some languages put the period first ("上午 6:04"); leave those whole.
    guard !period.contains(where: \.isNumber) else { return (text, "") }
    return (String(text[..<space]), String(period))
}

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
            Text(to == nil ? "--:--" : "now")
        }
    }
}

// MARK: - Hero

struct SkyHeroView: View {
    let state: SkyState
    let timeZone: TimeZone
    var isFriday: Bool = false
    var reduceMotion: Bool = false

    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(Theme.font(.caption, .semibold))
                .tracking(2.5)
                // Tracking also adds a gap after the last letter; even it out.
                .padding(.leading, 2.5)
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.opacity)

            // The old and new name dissolve into each other. Only the words: the
            // pills below are glass, and stay put while their contents change.
            ZStack {
                Group {
                    if let prayer = state.prayer, state.mode != .allDone {
                        title(for: prayer)
                    } else {
                        allDoneTitle
                    }
                }
                .id(state.prayer)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace(.downUp)))
            }

            pills
                .padding(.top, 6)
        }
        .animation(reduceMotion ? TrackerMotion.fade : TrackerMotion.follow, value: subject)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11yLabel)
    }

    /// What the hero is about; it animates when any part changes.
    private var subject: Subject {
        Subject(mode: state.mode, prayer: state.prayer, time: state.prayerTime)
    }

    private struct Subject: Equatable {
        let mode: SkyHeroMode
        let prayer: Prayer?
        let time: Date?
    }

    private var allDoneTitle: some View {
        // As tall as a prayer's name and Arabic line, so completing the day
        // doesn't move anything else on the page.
        title(for: .isha).hidden()
            .frame(maxWidth: .infinity)
            .overlay {
                Text("All 5 prayed")
                    .font(Theme.font(size: 54, .bold))
                    .foregroundStyle(nameGradient)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .capCentered(54)
            }
    }

    private func title(for prayer: Prayer) -> some View {
        VStack(spacing: 4) {
            // "Jumu'ah" alone on Fridays: the full "Jumu'ah / Dhuhr" would run
            // under the sun. The Arabic line and the row below give both.
            Text(prayer.shortDisplayName(friday: isFriday))
                .font(Theme.font(size: 68, .bold))
                .foregroundStyle(nameGradient)
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                // El Messiri has tall line spacing; pull its neighbours in.
                .padding(.top, -14)
                .padding(.bottom, -22)
            Text(prayer.displayArabicName(friday: isFriday))
                .font(Theme.font(.title3))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.top, 4)
        }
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
            .transition(.opacity)
        } else {
            // Side by side, or stacked when large text makes them too wide.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { timePill; countdownPill }
                VStack(spacing: 8) { timePill; countdownPill }
            }
            .transition(.opacity)
        }
    }

    private var timePill: some View {
        glassPill {
            Image(systemName: "clock")
            Text(timeString(state.prayerTime))
                .contentTransition(reduceMotion ? .opacity : .numericText())
        }
    }

    private var countdownPill: some View {
        glassPill {
            Image(systemName: "hourglass")
            HStack(spacing: 4) {
                Text(state.mode == .current ? "ends in" : "in")
                    .foregroundStyle(.white.opacity(0.85))
                    .contentTransition(.opacity)
                LiveCountdown(to: state.countdownTo)
                    .id(state.countdownTo)
                    .transition(.opacity)
            }
        }
    }

    private func glassPill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 6) { content() }
            .font(Theme.monoNumber(.subheadline, .medium))
            .foregroundStyle(SkyTone.text)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(SkyTone.glass, lineWidth: 1))
    }

    private var nameGradient: LinearGradient {
        LinearGradient(colors: [.white, Color(hex: 0xFFE9C7)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func timeString(_ date: Date?) -> String {
        // A full space before AM/PM; the system's narrow one looks cramped here.
        let parts = trackerTime(date, in: timeZone)
        return parts.period.isEmpty ? parts.clock : "\(parts.clock)\u{A0}\(parts.period)"
    }

    private var a11yLabel: String {
        let name = state.prayer?.shortDisplayName(friday: isFriday) ?? ""
        switch state.mode {
        case .allDone:
            let fajr = state.tomorrowFajr.map { ". Fajr tomorrow at \(timeString($0))" } ?? ""
            return "All five prayers done today\(fajr)"
        case .next:
            return "Next prayer, \(name), at \(timeString(state.prayerTime))"
        case .current:
            return "Time for \(name), ends at \(timeString(state.countdownTo))"
        }
    }
}

// MARK: - Prayer bubble

enum BubbleState { case prayed, featured, upcoming }

struct PrayerBubble: View {
    let prayer: Prayer
    let state: BubbleState
    /// The featured prayer's window is open ("now") rather than still ahead.
    var isCurrent: Bool = false
    let time: Date?
    let timeZone: TimeZone
    let canMark: Bool
    var isFriday: Bool = false
    var reduceMotion: Bool = false
    /// The streak's spark starts from this one.
    var launches: Bool = false
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 5) {
                disc

                // Laid out over a full-size line, so a long name that has to shrink
                // doesn't pull its bubble out of the row.
                Text(verbatim: "A")
                    .font(Theme.font(.caption2, .semibold))
                    .hidden()
                    .frame(maxWidth: .infinity)
                    .overlay {
                        Text(prayer.shortDisplayName(friday: isFriday))
                            .font(Theme.font(.caption2, .semibold))
                            .foregroundStyle(state == .featured ? .white : .white.opacity(0.88))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    // Name and time read as one label, not two lines.
                    .padding(.top, -1)
                    .padding(.bottom, -7)
                Text(trackerTime(time, in: timeZone).clock)
                    .font(Theme.monoNumber(size: 11, .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!canMark)
        .accessibilityLabel("\(prayer.shortDisplayName(friday: isFriday)), \(a11yState)")
        .accessibilityHint(canMark ? "Double tap to \(state == .prayed ? "unmark" : "mark")" : "")
    }

    /// Every look is always there and only its opacity changes, so a bubble can
    /// turn from one into another in step with its row.
    private var disc: some View {
        ZStack {
            Circle()
                .fill(SkyTone.glass)
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .opacity(state == .upcoming ? 1 : 0)
            Circle()
                .fill(.white)
                .shadow(color: .white.opacity(0.6), radius: 10)
                .opacity(state == .featured ? 1 : 0)
            Image(systemName: trackerSymbol(for: prayer))
                .font(.system(size: 20))
                .foregroundStyle(state == .featured ? SkyTone.orange : .white.opacity(0.8))
                .scaleEffect(state == .featured ? 1 : 0.9)
                .opacity(state == .prayed ? 0 : 1)
            PrayerCheck(isOn: state == .prayed, size: 44, reduceMotion: reduceMotion)
        }
        .frame(width: 44, height: 44)
        .sparkEnd(.check, active: launches)
        // Marked: at once. Becoming the next one: a beat after the mark.
        .animation(reduceMotion || state != .featured ? TrackerMotion.fade : TrackerMotion.follow,
                   value: state)
    }

    private var a11yState: String {
        switch state {
        case .prayed: "prayed"
        case .featured: isCurrent ? "now, not prayed" : "next"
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
    /// "in" for the next prayer, "ends in" for the current one.
    var countdownPrefix: String = "in"
    let countdownTo: Date?
    let hasArrived: Bool
    let done: Bool
    var isFriday: Bool = false
    /// Resolved height for the row; its contents scale gently with it so taller
    /// rows (on big phones) don't look empty.
    var rowHeight: CGFloat = 46
    /// How much larger than default the user's text size is (1 = default).
    var typeScale: CGFloat = 1
    var reduceMotion: Bool = false
    /// The streak's spark starts from this one.
    var launches: Bool = false
    let onToggle: () -> Void

    /// 1.0 at the minimum height, growing a little (capped) as the row grows.
    private var scale: CGFloat { min(1.25, max(1.0, rowHeight / typeScale / 48)) }
    private var textScale: CGFloat { scale * typeScale }

    var body: some View {
        Button(action: onToggle) { row }
            .buttonStyle(RowPressStyle())
            .disabled(!hasArrived)
            .accessibilityLabel(a11yLabel)
            .accessibilityHint(hasArrived ? "Double tap to \(done ? "unmark" : "mark")" : "Not yet time")
    }

    private var row: some View {
        HStack(spacing: 12) {
            iconTile
            VStack(alignment: .leading, spacing: 1) {
                // The Arabic name shows when there's room for both; with large
                // text, or Friday's longer name, the width goes to the name.
                Group {
                    if typeScale < 1.3 {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 7) { nameLabel; arabicLabel }
                            nameLabel
                        }
                    } else {
                        nameLabel
                    }
                }
                // Never shrink to share the row's height with the countdown line.
                .fixedSize(horizontal: false, vertical: true)
                if highlighted {
                    HStack(spacing: 3) {
                        Text("\(highlightLabel) · \(countdownPrefix)")
                        LiveCountdown(to: countdownTo)
                    }
                    .font(Theme.monoNumber(size: 11 * textScale, .semibold))
                    .foregroundStyle(SkyTone.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .transition(.opacity)
                }
            }
            // The tall name line makes the pair sit low; centre what's visible.
            .offset(y: highlighted ? -2 * textScale : 0)
            .animation(reduceMotion ? TrackerMotion.fade : TrackerMotion.follow, value: highlighted)
            // Fills the row itself: a Spacer here would claim half the free width.
            .frame(maxWidth: .infinity, alignment: .leading)
            timeLabel
            check
        }
        .padding(.horizontal, 14)
        .frame(height: rowHeight)
        .background(SkyTone.rowFill, in: Self.shape)
        .contentShape(Rectangle())
    }

    static let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    /// The orange frame around the featured row. The list owns the only one, so it
    /// can glide from a marked prayer to the next.
    static var highlight: some View {
        shape
            .strokeBorder(SkyTone.orange.opacity(0.9), lineWidth: 1.5)
            .shadow(color: SkyTone.orange.opacity(0.45), radius: 8)
    }

    /// Rows are wide, so they answer a touch with light and barely shrink.
    private struct RowPressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .overlay(TrackerPrayerRow.shape.fill(.white.opacity(configuration.isPressed ? 0.06 : 0)))
                .scaleEffect(configuration.isPressed ? 0.985 : 1)
                .animation(Theme.quickMotion, value: configuration.isPressed)
        }
    }

    private var nameLabel: some View {
        Text(prayer.displayName(friday: isFriday))
            .font(Theme.exactFont(size: 17 * textScale, .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .capCentered(17 * textScale)
    }

    private var arabicLabel: some View {
        Text(prayer.displayArabicName(friday: isFriday))
            .font(Theme.exactFont(size: 15 * textScale))
            .foregroundStyle(.white.opacity(0.7))
            .lineLimit(1)
            .capCentered(17 * textScale)
    }

    private var iconTile: some View {
        Image(systemName: trackerSymbol(for: prayer))
            .font(.system(size: 16 * scale))
            .foregroundStyle(.white)
            .frame(width: 38 * scale, height: 38 * scale)
            .background(iconGradient, in: RoundedRectangle(cornerRadius: 12 * scale, style: .continuous))
            .saturation(hasArrived ? 1 : 0.5)
            .opacity(hasArrived ? 1 : 0.85)
    }

    private var timeLabel: some View {
        let parts = trackerTime(time, in: timeZone)
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(parts.clock)
                .font(Theme.monoNumber(size: 16 * textScale, .semibold))
                .foregroundStyle(hasArrived ? .white : .white.opacity(0.65))
            if !parts.period.isEmpty {
                Text(parts.period)
                    .font(Theme.monoNumber(size: 10 * textScale, .semibold))
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .fixedSize()
    }

    private var check: some View {
        let size = 28 * scale
        return ZStack {
            Circle()
                .strokeBorder(highlighted ? SkyTone.orange : .white.opacity(hasArrived ? 0.35 : 0.18),
                              lineWidth: 2 * scale)
                .opacity(done ? 0 : 1)
                .animation(reduceMotion ? TrackerMotion.fade : TrackerMotion.follow, value: highlighted)
                .animation(TrackerMotion.fade, value: done)
            PrayerCheck(isOn: done, size: size, reduceMotion: reduceMotion)
        }
        .frame(width: size, height: size)
        .sparkEnd(.check, active: launches)
    }

    private var a11yLabel: String {
        let clock = time?.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone)) ?? "time unknown"
        let status = if done { "prayed" }
            else if highlighted { highlightLabel == "NOW" ? "now, not prayed" : "next prayer" }
            else { hasArrived ? "not prayed" : "upcoming" }
        return "\(prayer.shortDisplayName(friday: isFriday)), \(clock), \(status)"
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
