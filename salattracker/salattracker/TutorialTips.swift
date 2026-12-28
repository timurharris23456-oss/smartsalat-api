//
//  TutorialTips.swift
//  salattracker
//
//  The tutorial's four tips, over the real pages of the app: everything goes dark except
//  what a tip is about, which gets a gold border, and a card says what to do there.
//
//  The dark layer takes every touch, so nothing of the app below can be pressed. The one
//  thing to try is the circle in the first tip, and that is a button of this layer: it
//  only changes `Practice`, never a prayer.
//

import SwiftUI

// MARK: - What is lit up

/// The places of a tip on this screen.
struct TipSpots: Equatable {
    struct Spot: Equatable {
        enum Form: Equatable { case rounded(CGFloat), capsule, circle }
        let form: Form
        let rect: CGRect
    }

    /// Lit up, with a gold border.
    var lit: [Spot] = []
    /// Stays dark, although it reaches into what is lit up.
    var dark: CGRect?
    /// The gold ring around the practice circle.
    var ring: CGRect?
    /// The card stays off this, and points at its middle or at `pointAt`.
    var target: CGRect?
    var pointAt: CGFloat?
    /// The card is on the left of the target: a phone on its side has no room below it.
    var isBeside = false
    /// The card begins below this if it can, so that what is lit up stays large enough.
    var cardFrom: CGFloat?
    /// What is lit up is only an example, which is said here.
    var example: CGPoint?

    /// The largest globe with the Kaaba at its side.
    static let widestGlobe: CGFloat = 2 * GlobeSpot.largest + 100

    /// `place` finds a view by its name, measured from the corner of the screen. Until the
    /// page is there, nothing is lit.
    init(_ tip: Tip, screen: CGSize, cardTop: CGFloat?, place: (SpotlightID) -> CGRect?) {
        switch tip {
        case .mark:
            guard let row = place(.row), let circle = place(.circle) else { return }
            let side = circle.width + 27
            let ring = CGRect(x: circle.midX - side / 2, y: circle.midY - side / 2, width: side, height: side)
            let edge = row.insetBy(dx: -4, dy: -3)
            lit = [Spot(form: .rounded(19), rect: edge)]
            self.ring = ring
            target = edge.union(ring)
            pointAt = circle.midX
        case .history:
            guard let button = place(.history) else { return }
            let edge = button.insetBy(dx: -5.5, dy: -5.5)
            lit = [Spot(form: .capsule, rect: edge)]
            target = edge
        case .qibla:
            guard let words = place(.qiblaWords) else { return }
            if let globe = place(.qiblaGlobe), globe.minX >= words.maxX - 1 {
                let edge = globe.insetBy(dx: 6, dy: 0)
                lit = [Spot(form: .rounded(34), rect: edge)]
                target = edge
                isBeside = true
                if place(.qiblaExample) != nil { example = CGPoint(x: edge.midX, y: edge.minY + 1) }
                return
            }
            let top = words.minY - 10
            cardFrom = words.maxY + GlobeSpot.leastHeight + GlobeSpot.border
            let bottom = (cardTop ?? screen.height * 0.75) - 13
            // Around the globe, not the whole width of an iPad.
            let width = min(screen.width - 24, Self.widestGlobe)
            let edge = CGRect(x: (screen.width - width) / 2, y: top, width: width, height: max(60, bottom - top))
            lit = [Spot(form: .rounded(34), rect: edge)]
            target = edge
            if place(.qiblaExample) != nil { example = CGPoint(x: edge.minX + 72, y: edge.minY) }
        case .streaks:
            guard let flame = place(.flame), let friends = place(.addFriend) else { return }
            let edge = flame.insetBy(dx: -flame.width * 0.032, dy: -flame.width * 0.032)
            lit = [Spot(form: .circle, rect: edge), Spot(form: .circle, rect: friends.insetBy(dx: -3, dy: -3))]
            target = edge
            dark = place(.invitation)?.insetBy(dx: -2, dy: -2)
        }
    }
}

private extension TipSpots.Spot {
    var shape: AnyShape {
        switch form {
        case .rounded(let corner): AnyShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        case .capsule: AnyShape(Capsule())
        case .circle: AnyShape(Circle())
        }
    }
}

/// Where the card goes: above or below what it is about, wherever it fits, and never
/// under the clock or the home bar.
struct TipPlace: Equatable {
    static let margin: CGFloat = 16
    static let gap: CGFloat = 17
    static let edge: CGFloat = 12
    static let widest: CGFloat = 440
    /// With less room than this beside its spot, the card lies over it instead.
    static let least: CGFloat = 150

    let frame: CGRect
    /// The side its arrow is on, or none when it doesn't point at anything.
    let arrow: VerticalEdge?
    let arrowX: CGFloat

    static func width(spots: TipSpots, screen: CGSize, insets: EdgeInsets) -> CGFloat {
        let end = if spots.isBeside, let target = spots.target { target.minX } else { screen.width - insets.trailing }
        return min(widest, end - insets.leading - 2 * margin)
    }

    /// `natural` is how tall the card is when all its words show without scrolling.
    init(tip: Tip, spots: TipSpots, screen: CGSize, insets: EdgeInsets, natural: CGFloat) {
        let width = Self.width(spots: spots, screen: screen, insets: insets)
        let top = insets.top + 8
        let bottom = screen.height - max(insets.bottom, Self.edge)
        func frame(_ y: CGFloat, _ height: CGFloat) -> CGRect {
            let middle = spots.target?.midX ?? screen.width / 2
            let low = insets.leading + Self.margin, high = screen.width - insets.trailing - Self.margin - width
            return CGRect(x: min(high, max(low, middle - width / 2)), y: y, width: width, height: height)
        }

        let chosen: (CGRect, VerticalEdge?)
        if spots.isBeside {
            let height = min(natural, bottom - top)
            let x = insets.leading + Self.margin
            chosen = (CGRect(x: x, y: bottom - height, width: width, height: height), nil)
        } else if let target = spots.target, tip != .qibla {
            let above = target.minY - Self.gap - top
            let below = bottom - target.maxY - Self.gap
            let prefersAbove = tip == .mark
            let goesAbove = if prefersAbove { above >= natural || above >= below } else { below < natural && above > below }
            let height = min(natural, goesAbove ? above : below)
            if height >= min(natural, Self.least) {
                chosen = goesAbove ? (frame(target.minY - Self.gap - height, height), .bottom)
                    : (frame(target.maxY + Self.gap, height), .top)
            } else {
                let height = min(natural, bottom - top)
                chosen = (frame(bottom - height, height), nil)
            }
        } else {
            // The globe takes the room that is left above the card, which is at least half.
            let most = min((bottom - top) * 0.5, bottom - (spots.cardFrom ?? 0))
            let height = min(natural, tip == .qibla ? max(Self.least, most) : bottom - top)
            chosen = (frame(bottom - height, height), spots.target == nil ? nil : .top)
        }
        (self.frame, arrow) = chosen
        let point = spots.pointAt ?? spots.target?.midX ?? chosen.0.midX
        arrowX = min(chosen.0.maxX - 30, max(chosen.0.minX + 30, point))
    }
}

/// Puts the card, and the two arrows it could have, where `TipPlace` says.
private struct TipLayout: Layout {
    let tip: Tip
    let spots: TipSpots
    let insets: EdgeInsets

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let width = TipPlace.width(spots: spots, screen: bounds.size, insets: insets)
        // A hair more, so that rounding never makes words scroll that fit.
        let natural = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)).height.rounded(.up) + 1
        let place = TipPlace(tip: tip, spots: spots, screen: bounds.size, insets: insets, natural: natural)
        let frame = place.frame.offsetBy(dx: bounds.minX, dy: bounds.minY)
        subviews[0].place(at: frame.origin, proposal: ProposedViewSize(frame.size))
        for (arrow, edge) in [(subviews[1], VerticalEdge.top), (subviews[2], .bottom)] {
            // The one that isn't needed waits outside the screen.
            let y = place.arrow != edge ? bounds.minY - 1000 : edge == .top ? frame.minY + 1 : frame.maxY - 1
            arrow.place(at: CGPoint(x: bounds.minX + place.arrowX, y: y), anchor: edge == .top ? .bottom : .top,
                        proposal: .unspecified)
        }
    }
}

// MARK: - The layer over the app

struct TipOverlay: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    let anchors: [SpotlightID: Anchor<CGRect>]
    let proxy: GeometryProxy

    /// The tip whose page took too long: its card is shown without anything lit up.
    @State private var late: Tip?

    private static let wash = Color(hex: 0x07061A).opacity(0.80)

    var body: some View {
        let insets = proxy.safeAreaInsets
        let screen = CGSize(width: proxy.size.width + insets.leading + insets.trailing,
                            height: proxy.size.height + insets.top + insets.bottom)
        let tip = onboarding.tip
        let spots = TipSpots(tip, screen: screen, cardTop: onboarding.cardTop) { id in
            anchors[id].map { proxy[$0].offsetBy(dx: insets.leading, dy: insets.top) }
        }
        let isReady = spots.target != nil || late == tip
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Self.wash
                if isReady {
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(spots.lit.enumerated()), id: \.offset) { _, spot in
                            spot.shape.frame(width: spot.rect.width, height: spot.rect.height)
                                .position(x: spot.rect.midX, y: spot.rect.midY)
                        }
                        if let dark = spots.dark {
                            Capsule().frame(width: dark.width, height: dark.height)
                                .position(x: dark.midX, y: dark.midY)
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
                    .blendMode(.destinationOut)
                    .id(tip)
                    .transition(.opacity)
                }
            }
            .compositingGroup()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0))   // takes every touch
            .accessibilityHidden(true)

            if isReady {
                TipLayer(onboarding: onboarding, tip: tip, spots: spots, insets: insets)
                    .id(tip)
                    .transition(.opacity)
            }
        }
        .frame(width: screen.width, height: screen.height)
        .animation(.easeInOut(duration: 0.3), value: isReady)
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onboarding.skipTips)
        .transition(.opacity)
        .task(id: tip) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { late = tip }
        }
    }
}

/// The borders, the practice circle and the card of one tip.
private struct TipLayer: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    let tip: Tip
    let spots: TipSpots
    let insets: EdgeInsets

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(spots.lit.enumerated()), id: \.offset) { _, spot in
                spot.shape.stroke(TipTone.gold, lineWidth: 2)
                    .frame(width: spot.rect.width, height: spot.rect.height)
                    .shadow(color: TipTone.glow.opacity(0.45), radius: 7)
                    .position(x: spot.rect.midX, y: spot.rect.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if let example = spots.example {
                ExampleTag().position(example).allowsHitTesting(false)
            }
            TipLayout(tip: tip, spots: spots, insets: insets) {
                TipCard(tip: tip, onSkip: onboarding.skipTips, onBack: onboarding.previousTip, onNext: onboarding.nextTip)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
                        if tip == .qibla, onboarding.tip == .qibla { onboarding.cardTop = top }
                    }
                    .accessibilitySortPriority(1)
                TipArrow().fill(TipTone.cardTop).frame(width: 27, height: 12).accessibilityHidden(true)
                TipArrow().rotation(.degrees(180)).fill(TipTone.cardBottom).frame(width: 27, height: 12).accessibilityHidden(true)
            }
            if let ring = spots.ring, let practice = onboarding.practice {
                PracticeCircle(practice: practice, side: ring.width, onTap: onboarding.tapPractice)
                    .position(x: ring.midX, y: ring.midY)
            }
        }
    }
}

enum TipTone {
    static let gold = Color(hex: 0xFFD28A)
    static let glow = Color(hex: 0xF7A21B)
    static let cardTop = Color(hex: 0x2D2761)
    static let cardBottom = Color(hex: 0x1D1842)
}

private struct TipArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX - 2.5, y: rect.minY + 1.8))
        path.addQuadCurve(to: CGPoint(x: rect.midX + 2.5, y: rect.minY + 1.8), control: CGPoint(x: rect.midX, y: rect.minY - 0.8))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Sits on the gold border.
private struct ExampleTag: View {
    var body: some View {
        Text("Example")
            .font(.footnote.weight(.bold))
            .foregroundStyle(AuthTone.onButton)
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(TipTone.gold, in: Capsule())
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - The practice circle

/// A gold ring to tap, with a finger that shows how, until it has been tapped.
private struct PracticeCircle: View {
    let practice: Practice
    let side: CGFloat
    let onTap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            Circle()
                .stroke(TipTone.gold, lineWidth: 2.25)
                .background { Circle().stroke(TipTone.glow.opacity(0.5), lineWidth: 11).blur(radius: 3.5) }
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .overlay { if !practice.isMarked { TappingFinger(isStill: reduceMotion).transition(.opacity) } }
        .animation(.easeInOut(duration: 0.2), value: practice.isMarked)
        .sensoryFeedback(.impact(weight: .light), trigger: practice.isMarked) { _, isMarked in isMarked }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(practice.prayer.shortDisplayName(friday: false)) circle, to practice")
        .accessibilityValue(practice.isMarked ? "Marked" : "Not marked")
        .accessibilityHint("Double tap to try it. Nothing is saved.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onTap)
    }
}

/// Taps the middle of the circle again and again, or only points at it.
private struct TappingFinger: View {
    let isStill: Bool

    struct Tap {
        var press = 0.0
        var wave = 0.0
        var waveOpacity = 0.0
    }

    var body: some View {
        Group {
            if isStill {
                Finger(tap: Tap())
            } else {
                Color.clear.keyframeAnimator(initialValue: Tap(), repeating: true) { content, tap in
                    content.overlay { Finger(tap: tap) }
                } keyframes: { _ in
                    KeyframeTrack(\.press) {
                        LinearKeyframe(0, duration: 0.45)
                        CubicKeyframe(1, duration: 0.22)
                        LinearKeyframe(1, duration: 0.08)
                        CubicKeyframe(0, duration: 0.30)
                        LinearKeyframe(0, duration: 0.45)
                    }
                    KeyframeTrack(\.wave) {
                        LinearKeyframe(0, duration: 0.63)
                        CubicKeyframe(1, duration: 0.55)
                        LinearKeyframe(1, duration: 0.32)
                    }
                    KeyframeTrack(\.waveOpacity) {
                        LinearKeyframe(0, duration: 0.60)
                        LinearKeyframe(0.9, duration: 0.05)
                        CubicKeyframe(0, duration: 0.55)
                        LinearKeyframe(0, duration: 0.30)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Finger: View {
        let tap: Tap

        var body: some View {
            ZStack {
                Circle().stroke(TipTone.gold, lineWidth: 2)
                    .frame(width: 20, height: 20)
                    .scaleEffect(0.6 + 1.7 * tap.wave)
                    .opacity(tap.waveOpacity)
                Image(systemName: "hand.point.up.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.55), radius: 4, y: 2)
                    .scaleEffect(1 - 0.10 * tap.press, anchor: .top)
                    // Its tip is a little below the middle, so that the circle can be seen.
                    .offset(x: 9, y: 34 - 6 * tap.press)
            }
        }
    }
}

// MARK: - The card

private struct TipCard: View {
    let tip: Tip
    let onSkip: () -> Void
    let onBack: () -> Void
    let onNext: () -> Void

    @Environment(\.dynamicTypeSize) private var type
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        let isLarge = type.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            if !isLarge {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title
                    Spacer(minLength: 0)
                    skip
                }
            }
            // Very large text scrolls, so that the buttons stay on the screen.
            ViewThatFits(in: .vertical) {
                words(withTitle: isLarge)
                ScrollView { words(withTitle: isLarge).padding(.bottom, 12) }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicatorsFlash(onAppear: true)
                    .mask {
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                        }
                    }
            }
            if isLarge { largeButtons.padding(.top, 12) } else { buttons.padding(.top, 13) }
        }
        .padding(.horizontal, 18)
        .padding(.top, 13)
        .padding(.bottom, 15)
        .background {
            let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
            shape.fill(LinearGradient(colors: [TipTone.cardTop, TipTone.cardBottom], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(.white.opacity(0.09), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 22, y: 8)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0))   // a miss beside a button does nothing
        .accessibilityElement(children: .contain)
        .task {
            // After the page behind it has changed.
            try? await Task.sleep(for: .seconds(0.45))
            if !Task.isCancelled { isRead = true }
        }
    }

    private var title: some View {
        Text(tip.title)
            .font(Theme.font(size: 21.5, .semibold, relativeTo: .title3))
            .foregroundStyle(.white)
            // Already large, and on one line it leaves more room for the words.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($isRead)
    }

    private func words(withTitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if withTitle { title }
            Text(tip.message)
                .font(.callout)
                .lineSpacing(2.5)
                .foregroundStyle(.white.opacity(0.88))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: 4) {
            dots
            Spacer(minLength: 0)
            if tip.previous != nil { back }
            next(isWide: false)
        }
    }

    /// Every word whole, and as little of the card as possible, which leaves more of it for
    /// the text above: in one row, a bit smaller if need be, or each on its own line.
    private var largeButtons: some View {
        VStack(alignment: .leading, spacing: 8) {
            dots
            ViewThatFits(in: .horizontal) {
                largeRow.dynamicTypeSize(...DynamicTypeSize.accessibility3)
                largeRow.dynamicTypeSize(...DynamicTypeSize.accessibility2)
                VStack(spacing: 4) {
                    next(isWide: true)
                    if tip.previous != nil { back }
                    skip
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
    }

    private var largeRow: some View {
        HStack(spacing: 0) {
            skip
            Spacer(minLength: 0)
            if tip.previous != nil { back }
            next(isWide: false)
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(Tip.allCases, id: \.self) { other in
                Capsule().fill(other == tip ? TipTone.gold : .white.opacity(0.36))
                    .frame(width: other == tip ? 20 : 6.5, height: other == tip ? 7.5 : 6.5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Tip \(tip.rawValue + 1) of \(Tip.allCases.count)")
    }

    private var skip: some View {
        Button(action: onSkip) {
            Text("Skip")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.82))
                .fixedSize()
                .padding(10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-10)
        .accessibilityLabel("Skip the tips")
    }

    private var back: some View {
        Button(action: onBack) {
            Text("Back")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func next(isWide: Bool) -> some View {
        Button(action: onNext) {
            Text(tip.next == nil ? "Done" : "Next")
                .font(.callout.weight(.bold))
                .foregroundStyle(AuthTone.onButton)
                .fixedSize()
                .padding(.horizontal, 25)
                .padding(.vertical, 6)
                .frame(maxWidth: isWide ? .infinity : nil, minHeight: 44)
                .background(AuthTone.button, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }
}
