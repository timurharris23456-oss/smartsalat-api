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

    var body: some View {
        GeometryReader { outer in
            let topInset = outer.safeAreaInsets.top
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        skyHeader(topInset: topInset).id("top")
                        listSection.id("prayers")
                            .padding(.horizontal, 18)
                            .padding(.top, 12)
                        Color.clear.frame(height: 8)
                    }
                }
                .coordinateSpace(name: Self.scrollSpace)
                .scrollBounceBehavior(.basedOnSize)
                .ignoresSafeArea(edges: .top)
                .background(SkyTone.page.ignoresSafeArea())
                .onChange(of: scrollTarget) { _, t in scrollTo(t, proxy) }
                .onAppear { scrollTo(scrollTarget, proxy) }
            }
        }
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
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            logoMark
            Text("SmartSalat")
                .font(Theme.font(.title3, .bold))
                .foregroundStyle(.white)
            Spacer()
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
        .padding(.horizontal, 12)
        .frame(height: 34)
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
        HStack(spacing: 5) {
            Image(systemName: "location.fill").font(.system(size: 10))
            Text("\(data.locationName) · \(data.dateString)")
        }
        .font(Theme.font(.footnote, .medium))
        .foregroundStyle(.white.opacity(0.9))
    }

    private var bubbleRow: some View {
        let featured = data.sky.mode == .allDone ? nil : data.sky.prayer
        return HStack(spacing: 6) {
            ForEach(Prayer.allCases) { prayer in
                let done = data.marked.contains(prayer)
                let hasArrived = data.times[prayer].map { $0 <= data.now } ?? false
                PrayerBubble(
                    prayer: prayer,
                    state: done ? .prayed : (featured == prayer ? .featured : .upcoming),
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

    private var listSection: some View {
        let done = data.marked.count
        let total = Prayer.allCases.count
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text("Today")
                    .font(Theme.font(.title3, .bold))
                    .foregroundStyle(.white)
                progressDots(done: done, total: total)
                Text("\(done) of \(total)")
                    .font(Theme.monoNumber(.subheadline, .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                historyButton
            }

            VStack(spacing: 5) {
                ForEach(Array(Prayer.allCases.enumerated()), id: \.element.id) { index, prayer in
                    let featured = data.sky.mode != .allDone && data.sky.prayer == prayer
                    TrackerPrayerRow(
                        prayer: prayer,
                        time: data.times[prayer],
                        timeZone: data.timeZone,
                        highlighted: featured,
                        highlightLabel: data.sky.mode == .current ? "NOW" : "NEXT",
                        countdownPrefix: data.sky.mode == .current ? "ends in" : "in",
                        countdownTo: featured ? data.sky.countdownTo : nil,
                        hasArrived: data.times[prayer].map { $0 <= data.now } ?? false,
                        done: data.marked.contains(prayer),
                        isFriday: data.isFriday,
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
            .frame(height: 32)
            .background(SkyTone.orange.opacity(0.16), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Prayer history")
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
