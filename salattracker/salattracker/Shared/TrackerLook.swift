//
//  TrackerLook.swift
//  salattracker
//
//  The Salat Tracker's colours, prayer icons, time format and check, shared with the
//  home screen widgets so both look the same.
//

import SwiftUI

/// Palette for the sky-lit tracker surface.
enum SkyTone {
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
/// lock screen widgets and notifications keep their icons.
func trackerSymbol(for prayer: Prayer) -> String {
    prayer == .asr ? "sun.horizon.fill" : prayer.symbolName
}

/// The same per-prayer gradient the app has always used for prayer icons.
func trackerGradient(for prayer: Prayer) -> LinearGradient {
    let colors: [Color] = switch prayer {
    case .fajr: [Color(hex: 0x6366F1), Color(hex: 0xF59E0B)]
    case .dhuhr: [Color(hex: 0xFBBF24), Color(hex: 0xF97316)]
    case .asr: [Color(hex: 0xFB923C), Color(hex: 0xEF4444)]
    case .maghrib: [Color(hex: 0xF472B6), Color(hex: 0x7C3AED)]
    case .isha: [Color(hex: 0x4F46E5), Color(hex: 0x1E1B4B)]
    }
    return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
}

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

/// A time like "5:02 PM", the way this language writes it. The clock is always named: with a
/// city chosen in another time zone, the phone's own clock would be wrong.
func clockString(_ date: Date, in timeZone: TimeZone) -> String {
    var style = Date.FormatStyle.dateTime.hour().minute()
    style.timeZone = timeZone
    return date.formatted(style)
}

/// The check's path, in proportion to the circle and centred by eye.
struct CheckTick: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        path.move(to: point(0.300, 0.520))
        path.addLine(to: point(0.440, 0.655))
        path.addLine(to: point(0.705, 0.365))
        return path
    }
}

/// Today's five prayers from Fajr to Isha: the tracker's green circle with its check,
/// only small, or an outline for a prayer that isn't marked. Each has its own place.
struct TodayChecks: View {
    let prayed: Set<Prayer>
    let size: CGFloat
    /// On a tinted or clear home screen everything has one colour: the check is cut out.
    var isFlat = false

    /// A tinted dark screen dims everything, so the outline is stronger there.
    private var outline: Color { .white.opacity(isFlat ? 0.8 : 0.55) }

    var body: some View {
        HStack(spacing: size * 2 / 7) {
            ForEach(Prayer.allCases) { prayer in
                Group {
                    if prayed.contains(prayer) {
                        check
                    } else {
                        Circle().strokeBorder(outline, lineWidth: max(1, size * 0.085))
                    }
                }
                .frame(width: size, height: size)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var check: some View {
        if isFlat {
            Circle().overlay { tick(.black).blendMode(.destinationOut) }.compositingGroup()
        } else {
            Circle()
                .fill(LinearGradient(colors: [SkyTone.greenLight, SkyTone.green], startPoint: .top, endPoint: .bottom))
                .overlay { tick(SkyTone.onGreen) }
        }
    }

    /// A little bolder than in the big circle, or it would be too fine at this size.
    private func tick(_ color: Color) -> some View {
        CheckTick().stroke(color, style: StrokeStyle(lineWidth: size * 0.125, lineCap: .round, lineJoin: .round))
    }
}
