//
//  QiblaView.swift
//  salattracker
//
//  The Qibla tab: a globe with you at the bottom and the way you face going up. Turn
//  until the golden way to Makkah lies on top of it. `QiblaView` connects the page to
//  the app; `QiblaPage` draws it from plain values.
//

import CoreLocation
import SwiftUI
import UIKit

struct QiblaView: View {
    @ObservedObject var store: PrayerStore
    @ObservedObject var locationManager: LocationManager
    let placeName: String
    /// The tutorial is showing this page, with its card covering what is below `coveredFrom`.
    var isOnTour = false
    var coveredFrom: CGFloat?

    @State private var compass = QiblaCompass(source: CompassSensor(), feeling: QiblaHaptics())
    @State private var example = QiblaCompass(source: ExampleHeading(), feeling: NoFeeling())

    var body: some View {
        // Without a location or a compass, the tutorial shows how the globe works.
        let isExample = isOnTour && !canWork
        QiblaPage(compass: isExample ? example : compass,
                  placeName: placeName,
                  path: isExample ? ExampleHeading.path : path,
                  access: isExample ? .granted : access,
                  isQuiet: isOnTour, coveredFrom: coveredFrom,
                  onAskForLocation: locationManager.requestLocation)
            .tourAnchor(.qiblaExample, active: isExample)
            .id(isExample)
    }

    private var canWork: Bool {
        guard access == .granted, path != nil, compass.hasSensor else { return false }
        return compass.state == .waiting || compass.state == .working
    }

    /// Nil until it is known where you are: an estimate would point the wrong way.
    private var path: QiblaPath? {
        store.selectedCity != nil || store.hasPreciseLocation ? QiblaPath(store.currentCoordinate) : nil
    }

    private var access: QiblaPage.Access {
        switch locationManager.authorizationStatus {
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        default: .granted
        }
    }
}

struct QiblaPage: View {
    enum Access { case notAsked, denied, granted }

    let compass: QiblaCompass
    let placeName: String
    let path: QiblaPath?
    let access: Access
    /// VoiceOver is reading something else, the tutorial's card.
    var isQuiet = false
    /// From here down, measured from the top of the screen, something lies over the page.
    var coveredFrom: CGFloat?
    let onAskForLocation: () -> Void

    @State private var map: UIImage?
    @State private var asksForFigure8 = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    var body: some View {
        layout
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { QiblaSky(compass: compass, followsCompass: showsGlobe).ignoresSafeArea() }
            .dynamicTypeSize(...SkyTone.largestType)
            .task { map = await GlobeMap.load() }
            .onChange(of: path, initial: true) { _, path in
                if let path { compass.direction = path.direction }
            }
            .onChange(of: runs, initial: true) { _, runs in
                if runs { compass.start() } else { compass.stop() }
            }
            .onDisappear { compass.stop() }
            // Not for a reading that is only bad for a moment.
            .task(id: compass.quality) {
                let isLow = compass.quality == .low
                guard isLow != asksForFigure8 else { return }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.4)) { asksForFigure8 = isLow }
                if isLow, runs, !isQuiet { AccessibilityNotification.Announcement(Self.figure8).post() }
            }
            .onChange(of: spokenCue) { _, cue in
                if let cue, !isQuiet { AccessibilityNotification.Announcement(cue).post() }
            }
    }

    static let figure8 = "Move your \(Pad.device) in a figure 8"

    /// The compass needs the location too, to know where true north is.
    private var runs: Bool { scenePhase == .active && access == .granted && path != nil }
    private var showsGlobe: Bool { notice == nil && compass.state == .working }

    // MARK: Layout

    @ViewBuilder
    private var layout: some View {
        if verticalSizeClass == .compact {
            // On its side, a phone has no room for a globe below the words.
            HStack(spacing: 0) {
                VStack(spacing: 14) {
                    QiblaHeader(compass: compass, placeName: placeName, showsCue: showsGlobe)
                    Spacer(minLength: 0)
                    info
                }
                .frame(maxWidth: 380)
                .padding(.leading, 20)
                stage
            }
            .padding(.vertical, 10)
        } else {
            VStack(spacing: 0) {
                QiblaHeader(compass: compass, placeName: placeName, showsCue: showsGlobe)
                    .padding(.top, 1.5)
                stage
                info
                    .frame(maxWidth: Pad.isPad ? Pad.page - 36 : 520)   // as wide as the tab bar
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }
        }
    }

    private var info: some View {
        QiblaInfoBar(path: path, quality: compass.state == .working ? compass.quality : nil)
    }

    private var stage: some View {
        GeometryReader { proxy in
            let spot = GlobeSpot(in: CGSize(width: proxy.size.width, height: freeHeight(proxy)),
                                 hint: asksForFigure8 && showsGlobe)
            ZStack {
                if showsGlobe, let map, let path {
                    QiblaStage(compass: compass, path: path, map: map, radius: spot.radius,
                               isLive: scenePhase == .active && !reduceMotion)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.45), value: showsGlobe && map != nil)
            .frame(width: spot.radius * 2, height: spot.radius * 2)
            .position(spot.center)

            if asksForFigure8, showsGlobe {
                QiblaFigure8()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, GlobeSpot.hintGap)
                    .transition(.opacity)
            }
            if let notice {
                QiblaNotice(notice: notice, action: { act(on: notice) })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: notice)
        .tourAnchor(.qiblaGlobe)
        .zIndex(-1)   // the rays shine behind the words
    }

    /// Above the tutorial's card, with some room for its gold border. On a phone on its
    /// side, the card is beside the globe.
    private func freeHeight(_ proxy: GeometryProxy) -> CGFloat {
        let height = proxy.size.height
        guard let coveredFrom, verticalSizeClass != .compact else { return height }
        let free = coveredFrom - GlobeSpot.border - proxy.frame(in: .global).minY
        return min(height, max(GlobeSpot.leastHeight, free))
    }

    // MARK: Something is missing

    private var notice: QiblaNotice.Kind? {
        switch access {
        case .notAsked: .askForLocation
        case .denied: .locationOff
        case .granted where path == nil: .locating
        case .granted:
            switch compass.state {
            case .silent: compass.hasSensor ? .compassSilent : .noCompass
            case .noTrueNorth: .noTrueNorth
            case .waiting, .working: nil
            }
        }
    }

    private func act(on notice: QiblaNotice.Kind) {
        switch notice {
        case .askForLocation, .locating: onAskForLocation()
        case .locationOff:
            if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
        case .compassSilent, .noCompass, .noTrueNorth:
            onAskForLocation()
            compass.restart()
        }
    }

    /// Said out loud by VoiceOver whenever there is something else to do.
    private var spokenCue: String? {
        guard showsGlobe, let cue = compass.cue else { return nil }
        return switch cue.stage {
        case .far: cue.turnsRight ? "Turn right" : "Turn left"
        case .close: cue.turnsRight ? "A little more to the right" : "A little more to the left"
        case .facing: "You're facing the Qibla"
        }
    }
}

// MARK: - An example for the tutorial

/// Turns from the side to the Qibla once, as someone does who follows the line, and stays
/// there. Seen from New York.
@MainActor
final class ExampleHeading: HeadingSource {
    static let path = QiblaPath(latitude: 40.71, longitude: -74)

    var onReading: ((CompassReading) -> Void)?
    let isAvailable = true
    private var turning: Task<Void, Never>?

    func start() {
        turning?.cancel()
        turning = Task { [weak self] in
            let still = UIAccessibility.isReduceMotionEnabled
            let (begin, frames) = (1.0, 75.0)
            var frame = still ? frames : -begin / 0.03
            while !Task.isCancelled, frame <= frames {
                let share = min(1, max(0, frame / frames))
                let left = 48 * (1 - share * share * (3 - 2 * share))
                self?.onReading?(CompassReading(heading: Self.path.direction - left, accuracy: 5))
                try? await Task.sleep(for: .seconds(0.03))
                frame += 1
            }
        }
    }

    func stop() { turning?.cancel() }
}

@MainActor
final class NoFeeling: QiblaFeeling {
    func prepare() {}
    func tick(nearness: Double) {}
    func arrive() {}
    func rest() {}
}

/// Where the globe goes between the words and the info bar.
nonisolated struct GlobeSpot: Equatable {
    static let hintHeight: CGFloat = 32
    static let hintGap: CGFloat = 10
    /// The least room above it, for its glow, and below it, for a Kaaba right behind you.
    static let above: CGFloat = 26
    static let below: CGFloat = 22
    static let largest: CGFloat = 300
    /// In the tutorial, the card leaves this much, or you and the Kaaba wouldn't both be
    /// on the globe (see `GlobePose.leastGap`), and this much more for the gold border.
    static let leastHeight: CGFloat = above + 2 * 92 + below
    static let border: CGFloat = 22

    let center: CGPoint
    let radius: CGFloat

    init(in area: CGSize, hint: Bool) {
        let taken = hint ? Self.hintHeight + Self.hintGap : 0
        let room = area.height - Self.above - Self.below
        radius = max(40, min(Self.largest, area.width * 172 / 393, (room - taken) / 2))
        // A bit nearer to the info bar than to the words, like in the design. The hint
        // only moves it when there is no space for it below.
        let spare = max(0, room - 2 * radius)
        let y = Self.above + spare * 0.675 + radius
        center = CGPoint(x: area.width / 2, y: min(y, area.height - taken - 8 - radius))
    }
}

// MARK: - Words

private struct QiblaHeader: View {
    let compass: QiblaCompass
    let placeName: String
    let showsCue: Bool
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0

    var body: some View {
        let type = min(1.3, max(0.9, scale))
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                QiblaPin().frame(width: 7.5, height: 10)
                Text(placeName).font(.system(size: 13.5 * type, weight: .bold))
            }
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 29.5 * type)
            .background(.white.opacity(0.15), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.20), lineWidth: 1.25))
            .padding(.horizontal, 20)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your place: \(placeName)")

            ZStack {
                if showsCue, let cue = compass.cue {
                    QiblaCueText(cue: cue, type: type)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.45), value: showsCue)
            .frame(height: 63 + 16 * type)
            .tourAnchor(.qiblaWords)
            .padding(.top, 19)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct QiblaCueText: View {
    let cue: QiblaGuide.Cue
    let type: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Text(cue.stage == .facing ? "YOU’RE FACING" : "\(cue.degrees)° TO GO")
                .font(.system(size: 12 * type, weight: .heavy).monospacedDigit())
                .tracking(2.2)
                .foregroundStyle(cue.stage == .facing ? Color(hex: 0xFFE1A0) : .white.opacity(0.74))
                .frame(height: 16 * type)
                .offset(x: 1.1)   // the last letter's own spacing
            ZStack {
                QiblaTitle(cue: cue)
                    .id(Phrase(stage: cue.stage, turnsRight: cue.turnsRight || cue.stage == .facing))
                    .transition(.opacity)
            }
            // The font's lines are much taller than its letters: with less room than
            // that, the words would shrink.
            .frame(height: 90)
            .frame(height: 63)
        }
        .animation(.easeInOut(duration: 0.28), value: Phrase(stage: cue.stage, turnsRight: cue.turnsRight))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits([.isHeader, .updatesFrequently])
    }

    private struct Phrase: Hashable {
        let stage: QiblaGuide.Stage
        let turnsRight: Bool
    }

    private var spoken: String {
        let side = cue.turnsRight ? "right" : "left"
        return switch cue.stage {
        case .far: "Turn \(side), \(cue.degrees) degrees to go"
        case .close: "A little more to the \(side), \(cue.degrees) degrees to go"
        case .facing: "You're facing the Qibla"
        }
    }
}

private struct QiblaTitle: View {
    let cue: QiblaGuide.Cue

    var body: some View {
        HStack(spacing: 17) {
            if chevrons > 0, !cue.turnsRight { arrows.scaleEffect(x: -1) }
            Text(words)
                .font(Theme.exactFont(size: size, .bold))
                .foregroundStyle(LinearGradient(colors: [.white, .white, Color(hex: 0xFFE9C7)],
                                                startPoint: .top, endPoint: .bottom))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if chevrons > 0, cue.turnsRight { arrows }
        }
        .padding(.horizontal, 20)
        // All three have the top of their capitals at the same height.
        .offset(y: 0.4225 * size - 22)
    }

    private var words: String {
        switch cue.stage {
        case .far: cue.turnsRight ? "Turn right" : "Turn left"
        case .close: "A little more"
        case .facing: "The Qibla"
        }
    }

    private var size: CGFloat {
        switch cue.stage {
        case .far: 46
        case .close: 42
        case .facing: 54
        }
    }

    private var chevrons: Int {
        switch cue.stage {
        case .far: 3
        case .close: 1
        case .facing: 0
        }
    }

    /// The brightest one is the furthest that way.
    private var arrows: some View {
        HStack(spacing: 4.6) {
            ForEach(0..<chevrons, id: \.self) { index in
                Chevron()
                    .stroke(Color(hex: 0xFFBD4B), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 9.2, height: 22)
                    .opacity(1 - 0.33 * Double(chevrons - 1 - index))
            }
        }
        .padding(.trailing, 2.5)
        .offset(y: -Theme.capLift * size)
    }
}

private struct Chevron: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

/// The outline of a map pin with a dot in it.
private struct QiblaPin: View {
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, height = proxy.size.height
            Path { path in
                let round = width / 2
                path.move(to: CGPoint(x: round, y: height))
                path.addCurve(to: CGPoint(x: 0, y: round),
                              control1: CGPoint(x: width * 0.22, y: height * 0.80),
                              control2: CGPoint(x: 0, y: height * 0.62))
                path.addArc(center: CGPoint(x: round, y: round), radius: round,
                            startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                path.addCurve(to: CGPoint(x: round, y: height),
                              control1: CGPoint(x: width, y: height * 0.62),
                              control2: CGPoint(x: width * 0.78, y: height * 0.80))
                path.closeSubpath()
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
            Circle()
                .stroke(.white, lineWidth: 1.2)
                .frame(width: width * 0.30, height: width * 0.30)
                .position(x: width / 2, y: width / 2)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Info bar

private struct QiblaInfoBar: View {
    let path: QiblaPath?
    let quality: CompassQuality?
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0

    var body: some View {
        HStack(spacing: 0) {
            stat(path.map { QiblaWords.direction($0.direction) }, "Direction", spoken: path.map {
                QiblaWords.spokenDirection($0.direction)
            })
            divider
            stat(path.map { QiblaWords.distance($0) }, "To Makkah", spoken: path.map {
                QiblaWords.distance($0, width: .wide)
            })
            divider
            stat(qualityName, "Compass", color: qualityColor, spoken: qualityName)
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 71.5)
        .background {
            let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
            shape.fill(.white.opacity(0.13))
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.14)],
                                   startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3)), lineWidth: 1))
        }
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.14)).frame(width: 1, height: 40)
    }

    private func stat(_ value: String?, _ name: String, color: Color = Color(hex: 0xFBF1E7), spoken: String?) -> some View {
        let type = min(1.3, max(0.9, scale))
        return VStack(spacing: 3) {
            Text(value ?? "–")
                .font(.system(size: 18 * type, weight: .bold))
                .foregroundStyle(value == nil ? .white.opacity(0.5) : color)
            Text(name)
                .font(.system(size: 12.5 * type, weight: .medium))
                .foregroundStyle(.white.opacity(0.68))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(spoken ?? "Not known yet")
    }

    private var qualityName: String? {
        switch quality {
        case .good: "Good"
        case .okay: "Okay"
        case .low: "Low"
        case nil: nil
        }
    }

    private var qualityColor: Color {
        switch quality {
        case .good, nil: Color(hex: 0x5FE1A5)
        case .okay: Color(hex: 0xFFCB6B)
        case .low: Color(hex: 0xFF9A85)
        }
    }
}

private struct QiblaFigure8: View {
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "infinity").font(.system(size: 13, weight: .bold))
            Text(QiblaPage.figure8).font(.system(size: 13.5, weight: .semibold))
        }
        .foregroundStyle(Color(hex: 0xFFD9A0))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 14)
        .frame(height: GlobeSpot.hintHeight)
        .background(Color(hex: 0x14122C).opacity(0.86), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(hex: 0xFFB846).opacity(0.4), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Something is missing

/// Says in plain words what is missing, with a button that fixes it.
struct QiblaNotice: View {
    enum Kind: Equatable {
        case askForLocation, locationOff, locating, compassSilent, noCompass, noTrueNorth
    }

    let notice: Kind
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Color(hex: 0xFFB846))
                .frame(width: 76, height: 76)
                .background(.white.opacity(0.09), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))
                .accessibilityHidden(true)
            Text(title)
                .font(Theme.font(.title, .bold))
                .foregroundStyle(.white)
                .padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.76))
                .lineSpacing(3)
                .padding(.top, 4)
            Button(button, action: action)
                .buttonStyle(QiblaButtonStyle())
                .padding(.top, 22)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
    }

    private var symbol: String {
        switch notice {
        case .askForLocation, .locating: "location.fill"
        case .locationOff: "location.slash.fill"
        case .compassSilent, .noCompass, .noTrueNorth: "safari.fill"
        }
    }

    private var title: String {
        switch notice {
        case .askForLocation: "Where are you?"
        case .locationOff: "Location is off"
        case .locating: "Finding you…"
        case .compassSilent: "No compass signal"
        case .noCompass: "No compass here"
        case .noTrueNorth: "Can't find north yet"
        }
    }

    private var message: String {
        switch notice {
        case .askForLocation:
            "SmartSalat needs your location to show you the way to Makkah. It stays on your device."
        case .locationOff:
            "The Qibla depends on where you are. In Settings, tap Location and choose While Using the App."
        case .locating:
            "This only takes a moment. It works best near a window or outside."
        case .compassSilent:
            "Hold your \(Pad.device) away from metal and magnets, move it in a figure 8, then try again."
        case .noCompass:
            "This device has no compass, so it can't show you which way to turn. You can still use the direction below with any other compass."
        case .noTrueNorth:
            "Your \(Pad.device) needs your location for a moment to know where true north is."
        }
    }

    private var button: String {
        switch notice {
        case .askForLocation: "Turn on location"
        case .locationOff: "Open Settings"
        default: "Try again"
        }
    }
}

private struct QiblaButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(AuthTone.onButton)
            .padding(.horizontal, 28)
            .frame(minHeight: 50)
            .background(AuthTone.button, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.quickMotion, value: configuration.isPressed)
    }
}
