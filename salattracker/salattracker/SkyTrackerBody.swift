//
//  SkyTrackerBody.swift
//  salattracker
//
//  The visual body of the Salat Tracker tab — the sky header (logo, streak chip,
//  gear, location/date, hero, bubbles) over a stretchy, clipped, fading sky, then
//  the Today list. It takes plain data + callbacks so the real screen (ContentView)
//  and the DEBUG preview harness render the exact same layout.
//

import Combine
import SwiftUI

/// What the page can be scrolled to for the tutorial.
enum TrackerScroll: Hashable {
    case top
    case row(Prayer)
    /// The line with the History button.
    case history
}

/// Everything the tracker body needs, with no dependency on the store/auth.
struct TrackerData {
    var sky: SkyState
    var times: [Prayer: Date]
    var marked: Set<Prayer>
    var streak: Int
    var locationName: String
    var dateString: String
    var isFriday: Bool
    var now: Date
    var timeZone: TimeZone = .current
}

struct SkyTrackerBody: View {
    let data: TrackerData
    var reduceMotion: Bool = false
    /// False while something covers the page, so the sky can rest.
    var isUncovered: Bool = true
    /// True from opening History until it has closed again: a day fixed there
    /// changes the streak's number only once the chip can be seen.
    var holdsStreak: Bool = false
    /// The circle to try out in the tutorial, instead of the real one of that prayer.
    var practice: Practice? = nil
    /// What the tutorial needs to be on the screen.
    var scrollTarget: TrackerScroll? = nil
    let onToggleFard: (Prayer) -> Void
    let onSettings: () -> Void
    let onHistory: () -> Void
    /// A tap on the streak chip.
    let onStreak: () -> Void
    /// The streak chip has come to rest on a new number.
    var onStreakSettled: (Int) -> Void = { _ in }

    private static let scrollSpace = "skyScroll"

    // Layout constants used both to lay out and to size the rows to fill.
    private let listTopPad: CGFloat = 12
    private let todaySpacing: CGFloat = 8
    private let rowGap: CGFloat = 6
    private let bottomGap: CGFloat = 12
    private let minRowHeight: CGFloat = 46
    /// Keeps rows sensible on an iPad; every iPhone stays well below it.
    private let maxRowHeight: CGFloat = 96
    /// Follows the user's text size (1 = default), capped so rows stay usable.
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 1
    private var typeScale: CGFloat { min(1.7, max(1, textSize)) }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// Marks made here (for the light haptic) and days completed here (for the
    /// all-five moment). Only taps count, not marks that arrive from elsewhere.
    @State private var marks = 0
    @State private var celebration = 0

    /// The number on the streak chip, which waits for the spark to land.
    @State private var counter: StreakCounter
    /// The tap being applied, so the change it causes knows where it came from.
    @State private var tapped: SparkSource?
    @State private var chipIsVisible = true
    /// Briefly true once the page has settled in, to get the spark ready.
    @State private var isWarmingUp = false

    // Measured once per layout so the rows can grow to fill the leftover space.
    @State private var skyHeaderHeight: CGFloat = 0
    @State private var listHeaderHeight: CGFloat = 0
    /// What the buttons of an iPad's small window take from the top row.
    @State private var windowButtons: CGFloat = 0

    init(data: TrackerData, reduceMotion: Bool = false, isUncovered: Bool = true,
         holdsStreak: Bool = false, practice: Practice? = nil, scrollTarget: TrackerScroll? = nil,
         onToggleFard: @escaping (Prayer) -> Void,
         onSettings: @escaping () -> Void,
         onHistory: @escaping () -> Void,
         onStreak: @escaping () -> Void,
         onStreakSettled: @escaping (Int) -> Void = { _ in }) {
        self.data = data
        self.reduceMotion = reduceMotion
        self.isUncovered = isUncovered
        self.holdsStreak = holdsStreak
        self.practice = practice
        self.scrollTarget = scrollTarget
        self.onToggleFard = onToggleFard
        self.onSettings = onSettings
        self.onHistory = onHistory
        self.onStreak = onStreak
        self.onStreakSettled = onStreakSettled
        _counter = State(initialValue: StreakCounter(data.streak))
    }

    var body: some View {
        GeometryReader { outer in
            let topInset = outer.safeAreaInsets.top
            // The content spans from the very top edge (the sky ignores the top
            // safe area) down to the tab bar, so the fillable height is the
            // reader's height plus the top inset it extends into.
            let fillable = outer.size.height + topInset
            let rowHeight = resolvedRowHeight(fillable: fillable)
            // An iPad has room for larger words, unless it is a small one on its side or the
            // app is in a small window there.
            let isWide = Pad.isPad && outer.size.width >= Pad.page
            let isLarge = isWide && fillable > 900
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        skyHeader(topInset: topInset, isLarge: isLarge,
                                  spare: spareSky(fillable: fillable, rowHeight: rowHeight))
                            .id(TrackerScroll.top)
                        listSection(rowHeight: rowHeight, isWide: isWide)
                            .padding(.horizontal, 18)
                            .padding(.top, listTopPad)
                            .padColumn()
                        Color.clear.frame(height: bottomGap)
                    }
                    .dynamicTypeSize(wordSize(isLarge: isLarge))
                    .overlayPreferenceValue(SparkEndsKey.self) { spark(between: $0) }
                    .overlay(alignment: .top) { if isWarmingUp { SparkWarmUp() } }
                }
                .coordinateSpace(name: Self.scrollSpace)
                .ignoresSafeArea(edges: .top)
                .background(SkyTone.page.ignoresSafeArea())
                .overlay(alignment: .top) { if Pad.isPad { windowButtonRoom } }
                .onPreferenceChange(SkyHeaderHeightKey.self) { skyHeaderHeight = $0 }
                .onPreferenceChange(ListHeaderHeightKey.self) { listHeaderHeight = $0 }
                .task(id: scrollTarget) { await scroll(to: scrollTarget, proxy) }
            }
        }
        .dynamicTypeSize(...SkyTone.largestType)
        .sensoryFeedback(.impact(weight: .light), trigger: marks)
        .task { await warmUp() }
        .modifier(StreakEvents(counter: $counter, tapped: $tapped, data: data,
                               style: raiseStyle, chipIsVisible: chipIsVisible,
                               isUncovered: isUncovered, holdsStreak: holdsStreak,
                               onSettled: onStreakSettled))
        .onReceive(NotificationCenter.default
            .publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in
                isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }

    /// Clouds and stars move only while the page is being looked at, and not at
    /// all when the phone is saving power.
    private var skyIsLive: Bool { isUncovered && scenePhase == .active && !isLowPower }

    /// How a streak raised right now would be shown.
    private var raiseStyle: StreakCounter.Style {
        guard chipIsVisible, isUncovered else { return .plain }
        return reduceMotion ? .calm : .spark
    }

    /// The spark on its way from the tapped check to the flame, if there is one.
    /// It is only drawn: touches and scrolling go straight through.
    private func spark(between ends: [SparkEnd: Anchor<CGPoint>]) -> some View {
        GeometryReader { geo in
            if let play = counter.play, play.hasSpark, !reduceMotion,
               let check = ends[.check], let flame = ends[.flame] {
                SparkView(flight: SparkFlight(from: geo[check], to: geo[flame]), tapped: play.start)
                    .id(play.id)
                    // Called off half way, it goes out rather than vanishing.
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Only on a day that still has its first prayer, and so its spark, to come.
    private func warmUp() async {
        guard data.marked.isEmpty, !reduceMotion else { return }
        try? await Task.sleep(for: .seconds(0.6))
        isWarmingUp = !Task.isCancelled
        try? await Task.sleep(for: .seconds(0.5))
        isWarmingUp = false
    }

    private func launches(_ prayer: Prayer, _ place: SparkSource.Place) -> Bool {
        counter.play?.source == SparkSource(prayer: prayer, place: place)
    }

    /// One tap, wherever it lands (bubble or row): answer it, then apply it.
    private func tap(_ prayer: Prayer, in place: SparkSource.Place) {
        tapped = SparkSource(prayer: prayer, place: place)
        switch MarkMoment.tapping(prayer, marked: data.marked) {
        case .mark: marks += 1
        // The day's own success haptic comes with the store's change.
        case .complete: celebration += 1
        case .unmark: break
        }
        onToggleFard(prayer)
    }

    /// Height for each of the five prayer rows. On tall phones the rows grow so
    /// the list fills the space, leaving only `bottomGap` above the tab bar; on
    /// short phones they stay at `minRowHeight` and the page scrolls as before.
    private func resolvedRowHeight(fillable: CGFloat) -> CGFloat {
        let shortest = minRowHeight * typeScale
        guard fillable > 0, skyHeaderHeight > 0, listHeaderHeight > 0 else { return shortest }
        return max(shortest, min(maxRowHeight, (fillable - fixedHeight) / CGFloat(Prayer.allCases.count)))
    }

    /// Everything on the page but the rows.
    private var fixedHeight: CGFloat {
        skyHeaderHeight + listTopPad + listHeaderHeight + todaySpacing
            + rowGap * CGFloat(Prayer.allCases.count - 1) + bottomGap
    }

    /// What an upright iPad has left over goes to the sky, so the page ends at the tab bar.
    private func spareSky(fillable: CGFloat, rowHeight: CGFloat) -> CGFloat {
        guard Pad.isPad, skyHeaderHeight > 0, listHeaderHeight > 0 else { return 0 }
        return max(0, fillable - fixedHeight - rowHeight * CGFloat(Prayer.allCases.count))
    }

    /// The text size for everything but the rows, which go by their height.
    private func wordSize(isLarge: Bool) -> DynamicTypeSize {
        let sizes = DynamicTypeSize.allCases
        guard isLarge, let index = sizes.firstIndex(of: dynamicTypeSize) else { return min(dynamicTypeSize, SkyTone.largestType) }
        return min(sizes[min(index + 2, sizes.count - 1)], SkyTone.largestType)
    }

    private func scroll(to target: TrackerScroll?, _ proxy: ScrollViewProxy) async {
        guard let target else { return }
        // Once the page is laid out.
        try? await Task.sleep(for: .seconds(0.05))
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeInOut) {
            // A row as low as it goes and the button as high: the tip's card goes above
            // the one and below the other.
            if case .row = target { proxy.scrollTo(target, anchor: .bottom) } else { proxy.scrollTo(target, anchor: .top) }
        }
    }

    // MARK: - Sky header

    private func skyHeader(topInset: CGFloat, isLarge: Bool, spare: CGFloat) -> some View {
        VStack(spacing: 0) {
            topRow.padding(.leading, windowButtons)
            locationDateLine.padding(.top, 6)
            SkyHeroView(state: data.sky, timeZone: data.timeZone,
                        isFriday: data.isFriday, reduceMotion: reduceMotion)
                .padding(.top, 6 + spare * 0.45)
            bubbleRow(size: isLarge ? 56 : 44).padding(.top, 10 + spare * 0.55)
        }
        .padding(.horizontal, 18)
        .padColumn()
        .padding(.top, topInset + 4)
        .padding(.bottom, 10)
        .background {
            SkyBackground(phase: data.sky.phase, scrollSpace: Self.scrollSpace,
                          reduceMotion: reduceMotion, isLive: skyIsLive,
                          celebration: celebration)
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: SkyHeaderHeightKey.self, value: geo.size.height - spare)
            }
        )
    }

    /// As wide as the top row and in its place, but outside the scrolling page, where the
    /// system does not say how much room the buttons take.
    private var windowButtonRoom: some View {
        GeometryReader { row in
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowButtons = max(0, row.size.width - $0) }
                .padWindowButtons()
        }
        .frame(height: 34)
        .padding(.horizontal, 18)
        .padColumn()
        .padding(.top, 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            AppLogo(size: 34)
            Text("SmartSalat")
                .font(Theme.font(.title3, .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .capCentered(20, relativeTo: .title3)
            Spacer(minLength: 0)
            streakChip
            glassIconButton("gearshape.fill", label: "Settings", action: onSettings)
        }
    }

    private var streakChip: some View {
        Button(action: onStreak) {
            HStack(spacing: 5) {
                Text("🔥").font(.system(size: 15))
                    .modifier(FlamePop(trigger: celebration, reduceMotion: reduceMotion))
                    .modifier(FlameFlare(trigger: counter.landings))
                    .sparkEnd(.flame, active: counter.play != nil)
                RollingNumber(counter.shown)
                    .font(Theme.monoNumber(.subheadline, .bold))
                    .foregroundStyle(.white)
                    // Completing the day rolls the number into place again.
                    .id(celebration)
                    .transition(reduceMotion ? .opacity : .push(from: .bottom))
            }
            .animation(TrackerMotion.roll, value: counter.shown)
            .animation(reduceMotion ? TrackerMotion.fade : .spring(response: 0.6, dampingFraction: 0.75).delay(0.7),
                       value: celebration)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(chipGlow(.fill))
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(SkyTone.glass, lineWidth: 1))
            .contentShape(Capsule().inset(by: -5))
        }
        .buttonStyle(PressableStyle())
        .onGeometryChange(for: Bool.self) { [space = Self.scrollSpace] proxy in
            proxy.frame(in: .named(space)).midY > 0
        } action: { chipIsVisible = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Streak \(data.streak) days")
        .accessibilityHint("Opens SalatStreaks")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onStreak() }
        // Outside the element, so VoiceOver's frame stays the size of the chip.
        .overlay(chipGlow(.edge))
        .background(chipGlow(.halo))
    }

    private func chipGlow(_ layer: ChipGlow.Layer) -> some View {
        ChipGlow(layer: layer, trigger: counter.glows, isCalm: reduceMotion)
    }

    private func glassIconButton(_ systemName: String, label: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(SkyTone.glass, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private var locationDateLine: some View {
        // The pin is part of the text, so it stays with the first line if it wraps.
        Text("\(Image(systemName: "location.fill")) \(data.locationName) · \(data.dateString)")
            .font(Theme.font(.footnote, .medium))
            .foregroundStyle(.white.opacity(0.9))
            .multilineTextAlignment(.center)
            .accessibilityLabel("\(data.locationName), \(data.dateString)")
    }

    /// The bubble and row to highlight. None once the next prayer is tomorrow's
    /// Fajr: these show today's, so today's (perhaps missed) Fajr isn't "next".
    private var featured: Prayer? {
        guard let prayer = data.sky.prayer,
              data.sky.prayerTime == data.times[prayer] else { return nil }
        return prayer
    }

    private func bubbleRow(size: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(Prayer.allCases.enumerated()), id: \.element.id) { index, prayer in
                let done = data.marked.contains(prayer)
                let hasArrived = data.times[prayer].map { $0 <= data.now } ?? false
                PrayerBubble(
                    prayer: prayer,
                    state: done ? .prayed : (featured == prayer ? .featured : .upcoming),
                    isCurrent: data.sky.mode == .current,
                    time: data.times[prayer],
                    timeZone: data.timeZone,
                    canMark: hasArrived,
                    isFriday: data.isFriday,
                    reduceMotion: reduceMotion,
                    launches: launches(prayer, .bubble),
                    size: size,
                    onTap: { tap(prayer, in: .bubble) }
                )
                .modifier(BubbleWave(trigger: reduceMotion ? 0 : celebration, index: index))
            }
        }
    }

    // MARK: - List section

    private func listSection(rowHeight: CGFloat, isWide: Bool) -> some View {
        let done = data.marked.count
        let total = Prayer.allCases.count
        return VStack(spacing: todaySpacing) {
            HStack(spacing: 10) {
                Text("Today")
                    .font(Theme.font(.title3, .bold))
                    .foregroundStyle(.white)
                    .capCentered(20, relativeTo: .title3)
                Spacer(minLength: 0)
                if !dynamicTypeSize.isAccessibilitySize {
                    progressDots(done: done, total: total)
                }
                Text("\(done) of \(total)")
                    .font(Theme.monoNumber(.subheadline, .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(done)))
                    .animation(reduceMotion ? TrackerMotion.fade : TrackerMotion.fill, value: done)
                    .accessibilityLabel("\(done) of \(total) prayed")
                historyButton
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ListHeaderHeightKey.self, value: geo.size.height)
                }
            )
            .id(TrackerScroll.history)

            VStack(spacing: rowGap) {
                ForEach(Prayer.allCases) { prayer in
                    let practice = practice?.prayer == prayer ? practice : nil
                    let isExample = practice?.isExample ?? false
                    let isFeatured = featured == prayer && !isExample
                    TrackerPrayerRow(
                        prayer: prayer,
                        time: data.times[prayer],
                        timeZone: data.timeZone,
                        highlighted: isFeatured,
                        highlightLabel: data.sky.mode == .current ? "NOW" : "NEXT",
                        countdownPrefix: data.sky.mode == .current ? "ends in" : "in",
                        countdownTo: isFeatured ? data.sky.countdownTo : nil,
                        hasArrived: isExample || (data.times[prayer].map { $0 <= data.now } ?? false),
                        done: practice?.isMarked ?? data.marked.contains(prayer),
                        isFriday: data.isFriday,
                        rowHeight: rowHeight,
                        typeScale: typeScale,
                        reduceMotion: reduceMotion,
                        launches: launches(prayer, .row),
                        isPractice: practice != nil,
                        isExample: isExample,
                        largestScale: isWide ? 1.5 : 1.25,
                        onToggle: { tap(prayer, in: .row) }
                    )
                    .tourAnchor(.row, active: practice != nil)
                    .id(TrackerScroll.row(prayer))
                }
            }
            .overlay(alignment: .top) { highlight(rowHeight: rowHeight) }
        }
    }

    /// The orange frame, sitting on the featured row.
    @ViewBuilder
    private func highlight(rowHeight: CGFloat) -> some View {
        let index = featured.flatMap { Prayer.allCases.firstIndex(of: $0) }
        ZStack(alignment: .top) {
            if let index {
                TrackerPrayerRow.highlight
                    .frame(height: rowHeight)
                    .offset(y: CGFloat(index) * (rowHeight + rowGap))
                    // With Reduce Motion it fades across instead of travelling.
                    .id(reduceMotion ? index : 0)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? TrackerMotion.fade : TrackerMotion.follow, value: index)
        // The tutorial puts its own gold frame there.
        .opacity(practice != nil && practice?.prayer == featured ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func progressDots(done: Int, total: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<total, id: \.self) { i in
                Circle()
                    .fill(i < done ? SkyTone.green : Color.white.opacity(0.2))
                    .frame(width: 7, height: 7)
            }
        }
        .animation(reduceMotion ? TrackerMotion.fade : TrackerMotion.fill, value: done)
    }

    private var historyButton: some View {
        Button(action: onHistory) {
            HStack(spacing: 5) {
                Image(systemName: "calendar").font(.system(size: 12, weight: .semibold))
                Text("History").font(Theme.font(.subheadline, .semibold))
                    .capCentered(15, relativeTo: .subheadline)
            }
            .foregroundStyle(SkyTone.orange)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(minHeight: 32)
            .background(SkyTone.orange.opacity(0.16), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .tourAnchor(.history)
        .accessibilityLabel("Prayer history")
    }
}

// MARK: - Height measurement

/// Rendered height of the sky header, used to size the rows to fill the page.
private struct SkyHeaderHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Rendered height of the "Today" header row.
private struct ListHeaderHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - The streak chip's number

/// Everything that moves the streak chip along: the saved streak changing, the
/// spark landing, and whatever cuts it short.
private struct StreakEvents: ViewModifier {
    @Binding var counter: StreakCounter
    @Binding var tapped: SparkSource?
    let data: TrackerData
    let style: StreakCounter.Style
    let chipIsVisible: Bool
    let isUncovered: Bool
    let holdsStreak: Bool
    let onSettled: (Int) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SoundEffects.key) private var soundEffects = SoundEffects.isOnByDefault

    /// The next mark sends off a spark, so its sound should be ready.
    private var awaitsSpark: Bool {
        data.marked.isEmpty && style == .spark && scenePhase == .active && soundEffects
    }

    /// The next mark, or the spark in the air, ends in a heartbeat.
    private var awaitsBeat: Bool {
        (data.marked.isEmpty || counter.play != nil) && style != .plain && scenePhase == .active
    }

    /// Watched together, so a tap is matched with exactly the change it caused.
    private struct Saved: Equatable {
        let streak: Int
        let marked: Set<Prayer>
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: Saved(streak: data.streak, marked: data.marked)) { old, new in
                let source = tapped.flatMap {
                    new.marked.contains($0.prayer) && !old.marked.contains($0.prayer) ? $0 : nil
                }
                tapped = nil
                apply(instantly: scenePhase != .active) {
                    $0.update(to: new.streak, tapped: source, style: style)
                }
            }
            .task(id: counter.play?.id) { await run() }
            .task(id: awaitsSpark) {
                guard awaitsSpark else { return }
                // Let the page open first.
                try? await Task.sleep(for: .seconds(0.6))
                if !Task.isCancelled { SparkSound.shared.prepare() }
            }
            .task(id: awaitsBeat) { [awaitsBeat] in
                // Let the page open first, or let the second beat finish.
                try? await Task.sleep(for: .seconds(awaitsBeat ? 0.6 : 1))
                guard !Task.isCancelled else { return }
                if awaitsBeat { Heartbeat.shared.prepare() } else { Heartbeat.shared.rest() }
            }
            .onChange(of: counter.flight) { _, flight in
                if let flight { SparkSound.shared.play(at: flight.liftOff) } else { SparkSound.shared.end() }
            }
            .onChange(of: counter.pulse) { _, pulse in
                if let pulse { Heartbeat.shared.beat(at: pulse.moment) } else { Heartbeat.shared.callOff() }
            }
            .onChange(of: counter.raises) { announce() }
            .onChange(of: counter.settled) { _, streak in if let streak { onSettled(streak) } }
            // Cut short: the new number is there at once.
            .onChange(of: chipIsVisible) { _, isVisible in if !isVisible { interrupt() } }
            .onChange(of: isUncovered) { _, isUncovered in if !isUncovered { interrupt() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { interrupt() } }
            .onDisappear {
                interrupt()
                // Off screen, the change above may never be noticed.
                SparkSound.shared.end()
                Heartbeat.shared.rest()
            }
            .onChange(of: holdsStreak) { _, holds in
                if holds { apply(instantly: true) { $0.hold() } } else { counter.release() }
            }
    }

    /// Follows one flight by the clock, so it lands on time even if frames drop.
    private func run() async {
        guard let play = counter.play else { return }
        let landing = play.start.addingTimeInterval(SparkTiming.landing)
        if play.stage == .flying {
            guard await wait(until: landing) else { return }
            counter.land(play.id)
            guard await wait(until: landing.addingTimeInterval(SparkTiming.embers)) else { return }
            counter.burnOut(play.id)
            guard await wait(until: landing.addingTimeInterval(SparkTiming.glow)) else { return }
        } else {
            guard await wait(until: play.start.addingTimeInterval(SparkTiming.glow)) else { return }
        }
        counter.finish(play.id)
    }

    private func wait(until date: Date) async -> Bool {
        try? await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow)), tolerance: .zero)
        return !Task.isCancelled
    }

    private func interrupt() { apply(instantly: true) { $0.interrupt() } }

    private func apply(instantly: Bool, _ change: (inout StreakCounter) -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = instantly
        withTransaction(transaction) { change(&counter) }
    }

    private func announce() {
        guard scenePhase == .active else { return }
        var words = AttributedString("\(counter.shown) day streak")
        // Not cut off by VoiceOver reading out the prayer that was just marked.
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
    }
}

// MARK: - The all-five moment

/// The chip's flame flaring up once as the day is completed.
private struct FlamePop: ViewModifier {
    let trigger: Int
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : trigger) { content, scale in
            content.scaleEffect(scale, anchor: .bottom)
        } keyframes: { _ in
            LinearKeyframe(1, duration: 0.6)
            CubicKeyframe(1.32, duration: 0.24)
            SpringKeyframe(1, duration: 0.6, spring: .bouncy)
        }
    }
}

/// A small lift that passes through the five checks from left to right.
private struct BubbleWave: ViewModifier {
    let trigger: Int
    let index: Int

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { content, lift in
            content.offset(y: lift)
        } keyframes: { _ in
            LinearKeyframe(0, duration: 0.5 + Double(index) * 0.08)
            CubicKeyframe(-5, duration: 0.2)
            SpringKeyframe(0, duration: 0.6, spring: .smooth)
        }
    }
}
