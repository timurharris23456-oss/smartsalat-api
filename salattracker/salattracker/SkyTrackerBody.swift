//
//  SkyTrackerBody.swift
//  salattracker
//
//  The visual body of the Salat Tracker tab — the sky header (logo, streak chip,
//  gear, location/date, hero, bubbles) over a stretchy, clipped, fading sky, then
//  the Today list. It takes plain data + callbacks so the real screen (ContentView)
//  and the DEBUG preview harness render the exact same layout.
//

import SwiftUI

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
    var appeared: Bool = true
    /// Tour auto-scroll target (nil in the preview harness).
    var scrollTarget: TrackerScroll? = nil
    let onToggleFard: (Prayer) -> Void
    let onSettings: () -> Void
    let onHistory: () -> Void

    private static let scrollSpace = "skyScroll"

    // Layout constants used both to lay out and to size the rows to fill.
    private let listTopPad: CGFloat = 12
    private let todaySpacing: CGFloat = 8
    private let rowGap: CGFloat = 6
    private let bottomGap: CGFloat = 12
    private let minRowHeight: CGFloat = 46
    /// Keeps rows sensible on an iPad; every iPhone stays well below it.
    private let maxRowHeight: CGFloat = 84
    /// Follows the user's text size (1 = default), capped so rows stay usable.
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 1
    private var typeScale: CGFloat { min(1.7, max(1, textSize)) }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Measured once per layout so the rows can grow to fill the leftover space.
    @State private var skyHeaderHeight: CGFloat = 0
    @State private var listHeaderHeight: CGFloat = 0

    var body: some View {
        GeometryReader { outer in
            let topInset = outer.safeAreaInsets.top
            // The content spans from the very top edge (the sky ignores the top
            // safe area) down to the tab bar, so the fillable height is the
            // reader's height plus the top inset it extends into.
            let fillable = outer.size.height + topInset
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        skyHeader(topInset: topInset).id("top")
                        listSection(rowHeight: resolvedRowHeight(fillable: fillable)).id("prayers")
                            .padding(.horizontal, 18)
                            .padding(.top, listTopPad)
                        Color.clear.frame(height: bottomGap)
                    }
                }
                .coordinateSpace(name: Self.scrollSpace)
                .ignoresSafeArea(edges: .top)
                .background(SkyTone.page.ignoresSafeArea())
                .onPreferenceChange(SkyHeaderHeightKey.self) { skyHeaderHeight = $0 }
                .onPreferenceChange(ListHeaderHeightKey.self) { listHeaderHeight = $0 }
                .onChange(of: scrollTarget) { _, t in scrollTo(t, proxy) }
                .onAppear { scrollTo(scrollTarget, proxy) }
            }
        }
        .dynamicTypeSize(...SkyTone.largestType)
    }

    /// Height for each of the five prayer rows. On tall phones the rows grow so
    /// the list fills the space, leaving only `bottomGap` above the tab bar; on
    /// short phones they stay at `minRowHeight` and the page scrolls as before.
    private func resolvedRowHeight(fillable: CGFloat) -> CGFloat {
        let shortest = minRowHeight * typeScale
        guard fillable > 0, skyHeaderHeight > 0, listHeaderHeight > 0 else { return shortest }
        let count = CGFloat(Prayer.allCases.count)
        let fixed = skyHeaderHeight + listTopPad + listHeaderHeight + todaySpacing
            + rowGap * (count - 1) + bottomGap
        return max(shortest, min(maxRowHeight, (fillable - fixed) / count))
    }

    private func scrollTo(_ target: TrackerScroll?, _ proxy: ScrollViewProxy) {
        guard let target else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeInOut) {
                switch target {
                case .top: proxy.scrollTo("top", anchor: .top)
                case .prayers: proxy.scrollTo("prayers", anchor: .center)
                }
            }
        }
    }

    // MARK: - Sky header

    private func skyHeader(topInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            topRow
            locationDateLine.padding(.top, 6)
            SkyHeroView(state: data.sky, timeZone: data.timeZone,
                        isFriday: data.isFriday)
                .padding(.top, 6)
            bubbleRow.padding(.top, 10)
        }
        .padding(.horizontal, 18)
        .padding(.top, topInset + 4)
        .padding(.bottom, 10)
        .background {
            StretchySky(phase: data.sky.phase, scrollSpace: Self.scrollSpace,
                        reduceMotion: reduceMotion)
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: SkyHeaderHeightKey.self, value: geo.size.height)
            }
        )
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            logoMark
            Text("SmartSalat")
                .font(Theme.font(.title3, .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            streakChip.tourAnchor(.streak)
            glassIconButton("gearshape.fill", label: "Settings", action: onSettings)
                .tourAnchor(.settings)
        }
    }

    private var logoMark: some View {
        Image("SujoodIcon")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: 24, height: 16)
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(
                LinearGradient(colors: [Color(hex: 0xF7A21B), Color(hex: 0xE8740F)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var streakChip: some View {
        HStack(spacing: 5) {
            Text("🔥").font(.system(size: 15))
            Text("\(data.streak)")
                .font(Theme.monoNumber(.subheadline, .bold))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(SkyTone.glass, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Streak \(data.streak) days")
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

    private var bubbleRow: some View {
        HStack(spacing: 6) {
            ForEach(Prayer.allCases) { prayer in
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
                    onTap: { onToggleFard(prayer) }
                )
            }
        }
    }

    // MARK: - List section

    private func listSection(rowHeight: CGFloat) -> some View {
        let done = data.marked.count
        let total = Prayer.allCases.count
        return VStack(spacing: todaySpacing) {
            HStack(spacing: 10) {
                Text("Today")
                    .font(Theme.font(.title3, .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                if !dynamicTypeSize.isAccessibilitySize {
                    progressDots(done: done, total: total)
                }
                Text("\(done) of \(total)")
                    .font(Theme.monoNumber(.subheadline, .semibold))
                    .foregroundStyle(.white.opacity(0.7))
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

            VStack(spacing: rowGap) {
                ForEach(Array(Prayer.allCases.enumerated()), id: \.element.id) { index, prayer in
                    let isFeatured = featured == prayer
                    TrackerPrayerRow(
                        prayer: prayer,
                        time: data.times[prayer],
                        timeZone: data.timeZone,
                        highlighted: isFeatured,
                        highlightLabel: data.sky.mode == .current ? "NOW" : "NEXT",
                        countdownPrefix: data.sky.mode == .current ? "ends in" : "in",
                        countdownTo: isFeatured ? data.sky.countdownTo : nil,
                        hasArrived: data.times[prayer].map { $0 <= data.now } ?? false,
                        done: data.marked.contains(prayer),
                        isFriday: data.isFriday,
                        rowHeight: rowHeight,
                        typeScale: typeScale,
                        onToggle: { onToggleFard(prayer) }
                    )
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 14)
                    .animation(reduceMotion ? nil :
                        .spring(response: 0.5, dampingFraction: 0.85).delay(Double(index) * 0.05),
                        value: appeared)
                    .tourAnchor(.prayer, active: index == 0)
                }
            }
        }
    }

    private func progressDots(done: Int, total: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<total, id: \.self) { i in
                Circle()
                    .fill(i < done ? SkyTone.green : Color.white.opacity(0.2))
                    .frame(width: 7, height: 7)
            }
        }
    }

    private var historyButton: some View {
        Button(action: onHistory) {
            HStack(spacing: 5) {
                Image(systemName: "calendar").font(.system(size: 12, weight: .semibold))
                Text("History").font(Theme.font(.subheadline, .semibold))
            }
            .foregroundStyle(SkyTone.orange)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(minHeight: 32)
            .background(SkyTone.orange.opacity(0.16), in: Capsule())
        }
        .buttonStyle(PressableStyle())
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

// MARK: - Stretchy sky

/// The sky background, pinned to the top edge (behind the status bar / Dynamic
/// Island) and stretching on pull-down so no gap appears. The decoration is
/// clipped and a bottom fade — drawn on top — blends into the page color.
private struct StretchySky: View {
    let phase: SkyPhase
    let scrollSpace: String
    var reduceMotion: Bool

    var body: some View {
        GeometryReader { geo in
            let stretch = max(0, geo.frame(in: .named(scrollSpace)).minY)
            SkyBackground(phase: phase, reduceMotion: reduceMotion)
                .frame(width: geo.size.width, height: geo.size.height + stretch)
                .clipped()
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [SkyTone.page.opacity(0), SkyTone.page],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 130)
                }
                .offset(y: -stretch)
        }
    }
}
