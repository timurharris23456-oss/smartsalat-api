//
//  StreakHero.swift
//  salattracker
//
//  The top of the SalatStreaks page: the sky in my rank's colours, and the ring with my
//  flame and streak, which shrinks into a small card as the list is scrolled up. All of
//  it is only drawn; touches go to the list on top.
//

import SwiftUI
import UIKit

// MARK: - Sky

struct StreakSky: View {
    let look: StreakLook
    let layout: StreaksLayout
    let scroll: StreaksScroll

    var body: some View {
        let small = layout.progress(scroll.offset)
        let away = layout.pins ? 0 : max(0, scroll.offset)
        ZStack(alignment: .top) {
            Rectangle().fill(LinearGradient(stops: look.stops(collapsed: small), startPoint: .top, endPoint: .bottom))
            // The flame's light on the sky around it.
            Circle()
                .fill(RadialGradient(colors: [look.glow.color.opacity(0.50), look.glow.color.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 236 * layout.k))
                .frame(width: 472 * layout.k, height: 472 * layout.k)
                .position(x: layout.ring.x, y: layout.ring.y - away)
                .opacity(look.isDusk ? 0 : 1 - small)
            // What is left of it behind the small card.
            Ellipse()
                .fill(RadialGradient(colors: [look.glow.mixed(0.5, look.sky[2]).color.opacity(0.24), .clear],
                                     center: .center, startRadius: 0, endRadius: 190 * layout.k))
                .frame(width: 380 * layout.k, height: 380 * layout.k)
                .position(x: layout.ring.x, y: layout.cardTop)
                .opacity(look.isDusk ? 0 : small)
            StarField(count: 78, seed: 11, maxY: 0.98, opacity: 0.8, textAreas: Self.clear, size: 1.25)
                .frame(height: layout.ring.y + 20 * layout.k)
                .opacity(1 - 1.4 * small)
                .offset(y: -away)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Status bar and title.
    private static let clear = [CGRect(x: 0, y: 0, width: 1, height: 0.20), CGRect(x: 0, y: 0.20, width: 0.52, height: 0.17)]
}

// MARK: - Hero

struct StreakHero: View {
    let mine: MyStreak
    let layout: StreaksLayout
    let scroll: StreaksScroll
    var isLive = true
    var reduceMotion = false

    private var look: StreakLook { .of(mine) }

    var body: some View {
        // With Reduce Motion the ring scrolls away and the card fades in, and nothing
        // changes its size.
        let small = layout.progress(scroll.offset)
        let morph = reduceMotion ? 0 : small
        let away = layout.pins && !reduceMotion ? 0 : max(0, scroll.offset)
        ZStack(alignment: .topLeading) {
            if small > 0.01 {
                card(small).opacity(reduceMotion ? ramp(small, 0.75, 1) : ramp(small, 0.5, 0.95))
            }
            Group {
                ring(morph)
                flame(morph)
                goal(morph)
                number(morph)
            }
            .offset(y: -away)
            .opacity(reduceMotion ? 1 - ramp(small, 0.2, 0.6) : 1)
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: On the way

    /// The ring grows smaller with the flame and the number still in it. Only in the
    /// second half do they part and go to their places in the card.
    private func radius(_ small: CGFloat) -> CGFloat { blend(layout.ringRadius, Self.smallRadius, small) }

    private func place(_ below: CGFloat, to end: CGPoint, _ small: CGFloat) -> CGPoint {
        let inRing = CGPoint(x: layout.ring.x,
                             y: blend(layout.ring.y, middle, small) + below * radius(small) / layout.ringRadius)
        let share = ramp(small, 0.42, 0.96)
        return blend(inRing, end, share * share * (3 - 2 * share))
    }

    // MARK: The big ring

    private func ring(_ small: CGFloat) -> some View {
        let radius = radius(small)
        return ZStack {
            // It is drawn once at its full size; scrolling only makes the drawing smaller.
            StreakRing(fraction: mine.ring, look: look, radius: layout.ringRadius, line: layout.ringLine,
                       isLegend: mine.rank.next == nil)
                .scaleEffect(radius / layout.ringRadius)
                .opacity(1 - ramp(small, 0.45, 0.8))
            if small > 0.45, !reduceMotion {
                todayRing(radius: radius, line: blend(layout.ringLine, Self.smallLine, small))
                    .opacity(ramp(small, 0.45, 0.8))
            }
        }
        .position(place(0, to: smallRing, small))
    }

    private func goal(_ small: CGFloat) -> some View {
        HStack(spacing: 5.5 * layout.k) {
            if let next = mine.rank.next { RankPicture(badge: next, size: 27 * layout.k) }
            Text(mine.goal)
                .font(.system(size: 14.7 * layout.k, weight: .bold))
                .foregroundStyle(.white)
        }
        .padding(.leading, (mine.rank.next == nil ? 15 : 6.5) * layout.k)
        .padding(.trailing, 13 * layout.k)
        .frame(height: 31.5 * layout.k)
        .background(Color(hex: 0x1C152E), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.11), lineWidth: 1))
        .fixedSize()
        .position(x: layout.ring.x, y: layout.goalY)
        .opacity(1 - ramp(small, 0, 0.16))
    }

    private func flame(_ small: CGFloat) -> some View {
        StreakFlame(rank: mine.rank, isLit: mine.isLit, size: layout.flameSize,
                    moves: !reduceMotion, isRunning: isLive, air: 1 - ramp(small, 0.35, 0.9))
            .frame(width: layout.flameSize, height: layout.flameSize)
            .scaleEffect(max(Self.smallFlame / layout.flameSize, radius(small) / layout.ringRadius))
            .position(place(layout.flame.y - layout.ring.y, to: cardFlame, small))
    }

    private func number(_ small: CGFloat) -> some View {
        let text = StreakWords.number(mine.streak)
        let size = min(58 * layout.k, 58 * layout.k * 166 * layout.k / max(1, Self.width(of: text, size: 58 * layout.k)))
        return Text(text)
            .font(.system(size: size, weight: .heavy))
            .tracking(-0.5)
            .foregroundStyle(look.isDusk
                ? LinearGradient(colors: [Color(hex: 0xD0CFDB), Color(hex: 0xC2C1CE)], startPoint: .top, endPoint: .bottom)
                : LinearGradient(colors: [.white, Color(hex: 0xF1E6DB)], startPoint: .top, endPoint: .bottom))
            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(mine.streak)))
            .shadow(color: .black.opacity(0.42), radius: 9 * layout.k, y: 2)
            .fixedSize()
            .scaleEffect(max(min(1, smallNumberSize / size), radius(small) / layout.ringRadius))
            .position(place(layout.numberY - layout.ring.y, to: cardNumber, small))
    }

    // MARK: The small card

    private static let smallFlame: CGFloat = 46
    private static let smallRadius: CGFloat = 18
    private static let smallLine: CGFloat = 4.2

    private var middle: CGFloat { layout.cardTop + layout.cardHeight / 2 }
    private var smallNumberSize: CGFloat { 28 * min(1.25, layout.type) }
    private var smallNumberWidth: CGFloat { Self.width(of: StreakWords.number(mine.streak), size: smallNumberSize) }
    private var smallRing: CGPoint { CGPoint(x: layout.size.width - layout.margin - 34, y: middle) }
    private var cardFlame: CGPoint { CGPoint(x: layout.margin + 31, y: middle - 2) }
    private var cardNumber: CGPoint { CGPoint(x: layout.margin + 61 + smallNumberWidth / 2, y: middle + 0.5) }

    private func card(_ small: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        let words = layout.margin + 61 + smallNumberWidth + 11
        return ZStack(alignment: .topLeading) {
            shape.fill(StreakTone.card)
                .overlay(shape.strokeBorder(StreakTone.edge, lineWidth: 1))
                .frame(width: layout.cardWidth, height: layout.cardHeight)
                .offset(x: layout.margin, y: layout.cardTop)
            VStack(alignment: .leading, spacing: 1.5) {
                Text("day streak")
                    .font(.system(size: 15 * layout.type, weight: .bold))
                    .foregroundStyle(.white)
                Text(mine.invitation ?? (mine.rank.next == nil ? "Legend · Top rank" : mine.progress))
                    .font(.system(size: 13 * layout.type, weight: .medium))
                    .foregroundStyle(StreakTone.subtle)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: max(40, smallRing.x - 28 - words), height: layout.cardHeight, alignment: .leading)
            .offset(x: words, y: layout.cardTop)
            // Once the number and the ring are out of the way.
            .opacity(reduceMotion ? 1 : ramp(small, 0.84, 1))
            Text("\(mine.today.count)/5")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .position(smallRing)
                .opacity(reduceMotion ? 1 : ramp(small, 0.84, 1))
            if reduceMotion {
                // Nothing flies into the card, so it has its own flame, number and ring.
                Group {
                    if mine.isLit { RankPicture(flame: mine.rank, size: Self.smallFlame) } else { RankPicture(smoke: Self.smallFlame) }
                }
                .position(cardFlame)
                Text(StreakWords.number(mine.streak))
                    .font(.system(size: smallNumberSize, weight: .heavy))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .position(cardNumber)
                todayRing(radius: Self.smallRadius, line: Self.smallLine).position(smallRing)
            }
        }
    }

    private func todayRing(radius: CGFloat, line: CGFloat) -> some View {
        PrayerRing(prayed: mine.today, radius: radius, line: line, color: StreakLook.of(mine.rank).segment)
    }

    private static func width(of text: String, size: CGFloat) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .heavy)]).width
    }
}

// MARK: - Rings

/// The way to the next rank, with a light at its end and small marks around it.
struct StreakRing: View, Animatable {
    var fraction: Double
    let look: StreakLook
    let radius: CGFloat
    let line: CGFloat
    var isLegend = false

    // Every step of the way is drawn, so the light travels along the ring.
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        let share = min(1, max(0, fraction))
        let arc = Circle().trim(from: 0, to: share).rotation(.degrees(-90))
        let gradient = AngularGradient(stops: look.ring, center: .center, startAngle: .degrees(-90),
                                       endAngle: .degrees(-90 + 360 * max(0.02, share)))
        ZStack {
            Circle().fill(.black.opacity(look.isDusk ? 0.12 : 0.15)).padding(line / 2)
            marks(share)
            Circle().stroke(.white.opacity(look.isDusk ? 0.14 : 0.17), lineWidth: line)
            if share > 0 {
                if !look.isDusk {
                    arc.stroke(look.glow.color.opacity(0.42), style: StrokeStyle(lineWidth: line * 1.7, lineCap: .round))
                        .blur(radius: line * 1.35)
                    arc.stroke(look.glow.color.opacity(0.55), style: StrokeStyle(lineWidth: line * 1.1, lineCap: .round))
                        .blur(radius: line * 0.42)
                }
                arc.stroke(gradient, style: StrokeStyle(lineWidth: line, lineCap: share < 1 ? .round : .butt))
                if share < 1 { light(share) }
            }
        }
        .frame(width: radius * 2, height: radius * 2)
    }

    private func light(_ share: Double) -> some View {
        let angle = share * 2 * .pi
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: .center,
                                     startRadius: line * 0.2, endRadius: line * 0.66))
                .frame(width: line * 1.44, height: line * 1.44)
            Circle().fill(.white).frame(width: line * 0.62, height: line * 0.62)
        }
        .offset(x: radius * sin(angle), y: -radius * cos(angle))
    }

    /// Forty small marks. Those beside the filled part are brighter.
    private func marks(_ share: Double) -> some View {
        Canvas { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let unit = radius / 112
            for index in 0..<40 {
                let turn = Double(index) / 40
                let angle = turn * 2 * .pi
                let direction = CGPoint(x: sin(angle), y: -cos(angle))
                var mark = Path()
                mark.move(to: CGPoint(x: middle.x + direction.x * (radius + 9.8 * unit),
                                      y: middle.y + direction.y * (radius + 9.8 * unit)))
                mark.addLine(to: CGPoint(x: middle.x + direction.x * (radius + 14.8 * unit),
                                         y: middle.y + direction.y * (radius + 14.8 * unit)))
                let isReached = turn <= share && !look.isDusk && share > 0
                context.stroke(mark, with: .color(look.glow.mixed(0.62, .white).color.opacity(isReached ? 0.72 : 0.26)),
                               style: StrokeStyle(lineWidth: 1.35 * unit, lineCap: .round))
            }
        }
        .padding(-18 * radius / 112)
    }
}

/// A day: one part for each prayer, from Fajr at the top around to Isha.
struct PrayerRing: View {
    let prayed: Set<Prayer>
    let radius: CGFloat
    let line: CGFloat
    let color: Color
    var rest = Color.white.opacity(0.19)
    /// How far apart the parts are. Nil for round ends that just touch.
    var gap: CGFloat?

    var body: some View {
        ZStack {
            ForEach(Array(Prayer.allCases.enumerated()), id: \.element) { index, prayer in
                let color = prayed.contains(prayer) ? color : rest
                if let gap {
                    RingPart(index: index, line: line, gap: gap).fill(color).padding(-line / 2)
                } else {
                    Circle()
                        .trim(from: (Double(index) + room) / 5, to: (Double(index) + 1 - room) / 5)
                        .rotation(.degrees(-90))
                        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                }
            }
        }
        .frame(width: radius * 2, height: radius * 2)
    }

    /// Room for the round ends and a small gap between two parts.
    private var room: Double { Double((line * 0.72 + 1.1) / 2 / (2 * .pi * radius / 5)) }
}

/// One fifth of a ring, with a gap that is as wide inside as outside and soft corners.
private struct RingPart: Shape {
    let index: Int
    let line: CGFloat
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer - line
        let corner = line * 0.32
        let start = CGFloat(index) / 5 * 2 * .pi - .pi / 2
        let end = start + 2 * .pi / 5
        func begins(_ radius: CGFloat) -> CGFloat { start + asin(gap / 2 / radius) }
        func finishes(_ radius: CGFloat) -> CGFloat { end - asin(gap / 2 / radius) }
        func at(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
            CGPoint(x: middle.x + radius * cos(angle), y: middle.y + radius * sin(angle))
        }
        var path = Path()
        path.addArc(center: middle, radius: outer, startAngle: .radians(begins(outer) + corner / outer),
                    endAngle: .radians(finishes(outer) - corner / outer), clockwise: false)
        path.addQuadCurve(to: at(outer - corner, finishes(outer - corner)), control: at(outer, finishes(outer)))
        path.addLine(to: at(inner + corner, finishes(inner + corner)))
        path.addQuadCurve(to: at(inner, finishes(inner) - corner / inner), control: at(inner, finishes(inner)))
        path.addArc(center: middle, radius: inner, startAngle: .radians(finishes(inner) - corner / inner),
                    endAngle: .radians(begins(inner) + corner / inner), clockwise: true)
        path.addQuadCurve(to: at(inner + corner, begins(inner + corner)), control: at(inner, begins(inner)))
        path.addLine(to: at(outer - corner, begins(outer - corner)))
        path.addQuadCurve(to: at(outer, begins(outer) + corner / outer), control: at(outer, begins(outer)))
        path.closeSubpath()
        return path
    }
}

// MARK: - Under the ring

/// "Gold · 17 more to Platinum", or the gold label while nothing is prayed yet.
struct StreakLine: View {
    let mine: MyStreak
    let type: CGFloat

    /// One goes before the other comes, so their words are never on top of each other.
    private static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeInOut(duration: 0.6).delay(0.5)),
        removal: .opacity.animation(.easeOut(duration: 0.4)))

    var body: some View {
        ZStack {
            if let invitation = mine.invitation {
                Text(invitation)
                    .font(.system(size: 15 * type, weight: .bold))
                    .foregroundStyle(StreakTone.onGold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 13)
                    .frame(height: 32 * type)
                    .background(StreakTone.gold, in: Capsule())
                    .shadow(color: Color(hex: 0xF2A02E).opacity(0.35), radius: 9, y: 3)
                    .transition(Self.swap)
            } else {
                HStack(spacing: 8) {
                    if let badge = RankPicture(badge: mine.rank, size: 25 * type) { badge }
                    Text("\(Text(mine.rank.name).fontWeight(.bold).foregroundStyle(.white)) · \(mine.progress)")
                        .font(.system(size: 16 * type, weight: .semibold))
                        .foregroundStyle(StreakLook.of(mine.rank).glow.mixed(0.80, .white).color)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .transition(Self.swap)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }
}

/// Sunday to Saturday.
struct StreakWeek: View {
    let days: [StreakDay]
    let rank: StreakRank
    let type: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: 3.5) {
                    circle(day).frame(width: 48.5, height: 48.5)
                    Text(day.name)
                        .font(.system(size: 12 * type, weight: day.isToday ? .bold : .semibold))
                        .foregroundStyle(.white.opacity(day.isToday ? 1 : 0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(height: 14.5 * type)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.spoken)
            }
        }
    }

    private func circle(_ day: StreakDay) -> some View {
        ZStack {
            PrayerRing(prayed: day.prayed, radius: 17, line: 4.2, color: StreakLook.of(rank).segment)
                .opacity(day.isFuture ? 0.85 : 1)
            Group {
                switch day.flame {
                case .lit: RankPicture(flame: rank, size: 24)
                case .dark: RankPicture(smoke: 21).opacity(0.85)
                case .none: EmptyView()
                }
            }
            .transition(.opacity)
            if day.isToday { Circle().strokeBorder(.white, lineWidth: 1.9) }
        }
    }
}
