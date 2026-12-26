//
//  PrayerRing.swift
//  salattracker
//
//  The ring with one part for each of the day's five prayers, shared by the SalatStreaks
//  page, the calendars and the widgets.
//

import SwiftUI

/// A day: one part for each prayer, from Fajr at the top around to Isha.
struct PrayerRing: View {
    let prayed: Set<Prayer>
    let radius: CGFloat
    let line: CGFloat
    let color: Color
    var rest = Color.white.opacity(0.19)
    /// How far apart the parts are. Nil for round ends that just touch.
    var gap: CGFloat?
    /// Space between round ends, where they shouldn't touch.
    var space: CGFloat?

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
    private var room: Double {
        Double((space.map { $0 + line } ?? line * 0.72 + 1.1) / 2 / (2 * .pi * radius / 5))
    }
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
