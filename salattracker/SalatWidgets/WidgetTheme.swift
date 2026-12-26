//
//  WidgetTheme.swift
//  SalatWidgets
//
//  The small pieces the home screen widgets share: text styles, countdown, check, flame,
//  badge, photo and streak pill. Sizes are for a small widget 158 points high (iPhone 15
//  and 16) and grow and shrink with the widget.
//
//  On a tinted or clear home screen iOS takes the background away and turns every colour
//  into one, as see-through as it was. Solid shapes would become white blobs there, so
//  `isFlat` pieces are see-through or have their sign cut out.
//

import SwiftUI
import UIKit
import WidgetKit

enum W {
    static let greenLight = Color(hex: 0x4FD9A4)
    static let green = Color(hex: 0x2CB681)
    static let onGreen = Color(hex: 0x07301F)
    /// Dark glass behind small white text.
    static let glass = Color.black.opacity(0.27)

    static let name = LinearGradient(colors: [.white, Color(hex: 0xFFEFE3)], startPoint: .top, endPoint: .bottom)
}

extension WidgetRenderingMode {
    /// Tinted or clear: one colour and no background.
    var isFlat: Bool { self != .fullColor }
}

/// Lays its content out for the widget's real size. `unit` is 1 on a 158 points high one.
struct WidgetCanvas<Content: View>: View {
    /// The size the content was drawn for.
    let design: CGSize
    @ViewBuilder let content: (_ unit: CGFloat) -> Content

    var body: some View {
        GeometryReader { geo in
            content(min(geo.size.width / design.width, geo.size.height / design.height))
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

extension CGSize {
    static let smallWidget = CGSize(width: 158, height: 158)
    static let mediumWidget = CGSize(width: 338, height: 158)
    static let largeWidget = CGSize(width: 338, height: 354)
}

// MARK: - Text

/// A time like "5:02 PM", the way this language writes it.
func clockString(_ date: Date, in timeZone: TimeZone = .current) -> String {
    var style = Date.FormatStyle.dateTime.hour().minute()
    style.timeZone = timeZone
    return date.formatted(style)
}

/// "in 18 min" or "in 10 hr, 25 min", counting down by itself.
///
/// Three things only show on a real home screen:
/// - Not every live text keeps counting there. `.dateRange` with `.components` stands still;
///   `.durationOffset` with `.units` runs.
/// - The time until a prayer is negative, so it starts with a minus. That is cut off.
/// - A live text takes all the room it is given. Hidden texts that stand still, as wide as the
///   widest one until the next entry, hold its place.
struct Countdown: View {
    let time: Date
    /// The date of the entry that shows it.
    let now: Date

    var body: some View {
        Text("in \(widest)").hidden()
            .overlay(alignment: .leading) { Text("in") }
            .overlay(alignment: .trailing) {
                Text(widest).hidden()
                    .overlay(alignment: .trailing) { left }
                    .clipped()
            }
            .monospacedDigit()
            .multilineTextAlignment(.leading)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("in \(Text(time, style: .relative))"))
    }

    private var room: Duration { WidgetSchedule.widestCountdown(from: now, to: time) }

    private var widest: String {
        if #unavailable(iOS 18.0), room < .seconds(3600) {
            // iOS 17 also counts the seconds in the last hour.
            return (room + .seconds(59)).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
        }
        return room.formatted(WidgetSchedule.countdownStyle)
    }

    @ViewBuilder
    private var left: some View {
        if #available(iOS 18.0, *) {
            // As wide as the text with its minus, so the minus ends up outside the clipped part.
            Text((.zero - room).formatted(WidgetSchedule.countdownStyle)).hidden().fixedSize()
                .overlay(alignment: .leading) {
                    Text(.durationOffset(to: time), format: WidgetSchedule.countdownStyle)
                }
        } else {
            Text(time, style: .relative)
        }
    }
}

/// The countdown with an hourglass on dark glass.
struct CountdownCapsule: View {
    let time: Date
    let now: Date
    let unit: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        HStack(spacing: 5 * unit) {
            Image(systemName: "hourglass")
                .font(.system(size: 10 * unit, weight: .semibold))
                .accessibilityHidden(true)
            Countdown(time: time, now: now)
                .font(.system(size: 12.5 * unit, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9 * unit)
        .frame(height: 22 * unit)
        .background(mode.isFlat ? AnyShapeStyle(.white.opacity(0.16)) : AnyShapeStyle(W.glass), in: Capsule())
    }
}

// MARK: - Pictures

/// A ready-made picture. On a tinted home screen it keeps its light and dark parts.
struct WidgetPicture: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Group {
            if #available(iOS 18.0, *) {
                Image(name).resizable().widgetAccentedRenderingMode(.desaturated)
            } else {
                Image(name).resizable()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The flame of a streak in a row or pill: in its rank's colours, dark at 0.
struct SmallFlame: View {
    let streak: Int
    /// Without the see-through edge of the picture.
    let height: CGFloat

    var body: some View {
        WidgetPicture(name: streak > 0 ? "\(StreakRank.earned(by: streak).flame)_small" : "flame_out_small",
                      size: height / 0.875)
            .frame(width: height * 0.72, height: height)
            .offset(y: height * 0.054)
    }
}

/// The badge of a rank. A Starter has none yet.
struct RankBadge: View {
    let rank: StreakRank
    let size: CGFloat

    var body: some View {
        if let badge = rank.badge { WidgetPicture(name: badge, size: size) }
    }
}

/// A friend's or my own photo, or the first letter of the name.
struct WidgetAvatar: View {
    let entry: LeaderEntry
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if let url = SharedStore.avatarURL(entry.avatarFile), let image = UIImage(contentsOfFile: url.path) {
                if #available(iOS 18.0, *) {
                    Image(uiImage: image).resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill()
                } else {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            } else {
                Text(entry.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: letterColors, startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1.25))
        .accessibilityHidden(true)
    }

    private var letterColors: [Color] {
        mode.isFlat ? [.white.opacity(0.24), .white.opacity(0.16)] : AvatarColors.of(entry.id)
    }
}

/// My flame and streak on dark glass, at the top right.
struct StreakPill: View {
    let streak: Int
    let unit: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        HStack(spacing: 5 * unit) {
            SmallFlame(streak: streak, height: 16 * unit)
            Text(StreakWords.number(streak))
                .font(.system(size: 14 * unit, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.leading, 9 * unit)
        .padding(.trailing, 10 * unit)
        .frame(height: 25 * unit)
        .background(mode.isFlat ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(W.glass), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel("\(StreakWords.number(streak)) day streak")
    }
}

// MARK: - Check

/// The green check of a prayed prayer, with a soft light around it.
struct PrayedMark: View {
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        ZStack {
            if mode.isFlat {
                // Cut out, so that the check doesn't disappear in the one colour.
                Circle().overlay { tick(.black).blendMode(.destinationOut) }
                    .compositingGroup()
                    .widgetAccentable()
            } else {
                Circle()
                    .fill(RadialGradient(colors: [W.green.opacity(0.55), W.green.opacity(0)], center: .center,
                                         startRadius: size * 0.46, endRadius: size * 0.62))
                    .padding(-size * 0.12)
                Circle().fill(LinearGradient(colors: [W.greenLight, W.green], startPoint: .top, endPoint: .bottom))
                tick(W.onGreen)
            }
        }
        .frame(width: size, height: size)
    }

    private func tick(_ color: Color) -> some View {
        CheckTick().stroke(color, style: StrokeStyle(lineWidth: size * 0.092, lineCap: .round, lineJoin: .round))
    }
}
