//
//  TrackerMotion.swift
//  salattracker
//
//  The Salat Tracker's moments: the check that draws itself in, what a tap leads
//  to (which haptic, which celebration) and the timings they all share, so a row,
//  its bubble in the sky and the counters move as one.
//

import SwiftUI

/// Shared timings. A mark is answered at once; everything that follows from it
/// (the next prayer's highlight, the hero, the sky) comes a beat later.
enum TrackerMotion {
    /// The green circle popping in, with a small overshoot.
    static let fill = Animation.spring(response: 0.36, dampingFraction: 0.58)
    /// The check being drawn, once the circle has mostly arrived.
    static let draw = Animation.easeOut(duration: 0.28).delay(0.10)
    /// Taking a mark back: quick and plain.
    static let undo = Animation.easeOut(duration: 0.2)
    /// What a mark leads to: the highlight and hero moving on.
    static let follow = Animation.spring(response: 0.55, dampingFraction: 0.90).delay(0.22)
    /// The streak's number rolling over.
    static let roll = Animation.spring(response: 0.26, dampingFraction: 0.84)
    /// Everything, when Reduce Motion is on: a short fade.
    static let fade = Animation.easeInOut(duration: 0.25)
}

/// What tapping a prayer is about to do, decided before the tap is applied.
enum MarkMoment: Equatable {
    case mark        // one more prayer done
    case complete    // the fifth one: the day is complete
    case unmark      // taken back

    static func tapping(_ prayer: Prayer, marked: Set<Prayer>) -> MarkMoment {
        if marked.contains(prayer) { return .unmark }
        return marked.count == Prayer.allCases.count - 1 ? .complete : .mark
    }
}

// MARK: - The check

/// A green circle that springs in while its check draws itself. One view for both
/// states, so it can animate either way. Used by the list rows and the bubbles.
struct PrayerCheck: View {
    let isOn: Bool
    let size: CGFloat
    var reduceMotion: Bool = false

    /// Counts marks made while on screen; each one sends out a ring.
    @State private var pulse = 0

    var body: some View {
        ZStack {
            if !reduceMotion { ring }
            Circle()
                .fill(LinearGradient(colors: [SkyTone.greenLight, SkyTone.green],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: SkyTone.green.opacity(0.45), radius: size * 0.14)
                .scaleEffect(isOn || reduceMotion ? 1 : 0.3)
                .animation(animation(TrackerMotion.fill), value: isOn)
                .opacity(isOn ? 1 : 0)
                .animation(animation(.easeOut(duration: 0.07)), value: isOn)
            Tick()
                .trim(from: 0, to: isOn || reduceMotion ? 1 : 0)
                .stroke(SkyTone.onGreen, style: StrokeStyle(lineWidth: size * 0.092,
                                                            lineCap: .round, lineJoin: .round))
                .animation(animation(TrackerMotion.draw), value: isOn)
                // Solid from its first stroke; only taking it back fades.
                .opacity(isOn ? 1 : 0)
                .animation(isOn && !reduceMotion ? nil : animation(TrackerMotion.undo), value: isOn)
        }
        .frame(width: size, height: size)
        .onChange(of: isOn) { _, on in if on { pulse += 1 } }
        .accessibilityHidden(true)
    }

    private func animation(_ marking: Animation) -> Animation {
        if reduceMotion { return TrackerMotion.fade }
        return isOn ? marking : TrackerMotion.undo
    }

    /// A single soft ring that leaves the circle as it lands.
    private var ring: some View {
        Circle()
            .stroke(SkyTone.green, lineWidth: size * 0.032)
            .keyframeAnimator(initialValue: Ring(), trigger: pulse) { content, ring in
                content.scaleEffect(ring.scale).opacity(ring.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    LinearKeyframe(0.9, duration: 0.12)
                    CubicKeyframe(1.5, duration: 0.55)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0, duration: 0.10)
                    LinearKeyframe(0.42, duration: 0.04)
                    CubicKeyframe(0, duration: 0.52)
                }
            }
    }

    private struct Ring {
        var scale: CGFloat = 0.9
        var opacity: Double = 0
    }

    /// The check's path, in proportion to the circle and centred by eye.
    private struct Tick: Shape {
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
}

// MARK: - Type alignment

/// El Messiri's capitals sit high in its tall line box, so beside an icon or a
/// number in the system font it looks a point or two too high. This nudges it
/// down until the capitals are centred, without changing the layout.
private struct CapCentered: ViewModifier {
    @ScaledMetric private var drop: CGFloat

    init(size: CGFloat, relativeTo style: Font.TextStyle) {
        _drop = ScaledMetric(wrappedValue: size * Theme.capLift, relativeTo: style)
    }

    func body(content: Content) -> some View { content.offset(y: drop) }
}

extension View {
    /// For El Messiri text that scales with `style` (`size` is its default size).
    func capCentered(_ size: CGFloat, relativeTo style: Font.TextStyle) -> some View {
        modifier(CapCentered(size: size, relativeTo: style))
    }

    /// For El Messiri text at an explicit size.
    func capCentered(_ size: CGFloat) -> some View { offset(y: size * Theme.capLift) }
}
