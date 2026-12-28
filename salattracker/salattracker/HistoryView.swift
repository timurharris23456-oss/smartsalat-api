//
//  HistoryView.swift
//  salattracker
//
//  My past prayers: the month in rings, its numbers, and the selected day, where one tap
//  marks a prayer that was forgotten. Marking takes the app's normal path
//  (store.toggleFard), so the streak, the reminder, the widgets and the server follow
//  exactly as when marking on the main screen. `HistoryView` connects the page to the
//  app; `HistoryPage` draws it from plain values.
//

import SwiftUI

struct HistoryView: View {
    @ObservedObject var store: PrayerStore

    @State private var now = Date()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    private let service = PrayerTimeService()

    var body: some View {
        HistoryPage(records: store.records, streak: store.streak, clock: clock,
                    onToggle: { store.toggleFard($0, on: $1) }, onClose: { dismiss() })
            // At the start of every minute the next prayer may have come, or a new day.
            .task(id: scenePhase == .active) {
                while scenePhase == .active, !Task.isCancelled {
                    now = Date()
                    let wait = 60 - now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
                    try? await Task.sleep(for: .seconds(wait + 0.05))
                }
            }
    }

    private var clock: PrayerClock {
        PrayerClock(now: now) { day in
            service.prayers(on: day, at: store.currentCoordinate, timeZone: store.displayTimeZone)
                .map { [.fajr: $0.fajr, .dhuhr: $0.dhuhr, .asr: $0.asr, .maghrib: $0.maghrib, .isha: $0.isha] } ?? [:]
        }
    }
}

// MARK: - Page

struct HistoryPage: View {
    let records: [String: DayRecord]
    let streak: Int
    let clock: PrayerClock
    let onToggle: (Prayer, Date) -> Void
    let onClose: () -> Void

    @State private var month: PrayerMonth
    @State private var selected: String
    @State private var marks = 0

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    init(records: [String: DayRecord], streak: Int, clock: PrayerClock,
         onToggle: @escaping (Prayer, Date) -> Void, onClose: @escaping () -> Void) {
        self.records = records
        self.streak = streak
        self.clock = clock
        self.onToggle = onToggle
        self.onClose = onClose
        _month = State(initialValue: PrayerMonth(day: clock.today))
        _selected = State(initialValue: clock.today)
    }

    private var thisMonth: PrayerMonth { PrayerMonth(day: clock.today) }
    private var start: String { records.firstPrayerDay ?? clock.today }

    var body: some View {
        GeometryReader { proxy in
            let isWide = verticalSizeClass == .compact
            // Two columns on a phone on its side, otherwise one that isn't too wide.
            // Wider on an iPad that is upright, where there is room below for larger rings.
            let widest = Pad.isPad ? min(640, max(480, proxy.size.height * 0.52)) : 480
            let width = min(proxy.size.width - 37, isWide ? 760 : widest)
            VStack(spacing: 0) {
                topBar.frame(width: width)
                ScrollView {
                    Group {
                        if isWide { columns(width) } else { column(width) }
                    }
                    .padding(.top, 13)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                // What scrolls up fades away below the title.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 11)
                        Color.black
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .background { HistorySky() }
        .dynamicTypeSize(...SkyTone.largestType)
        .sensoryFeedback(.impact(weight: .light), trigger: marks)
        .accessibilityAction(.escape, onClose)
        .onChange(of: month) { _, new in withAnimation(motion) { show(new) } }
        .onChange(of: clock.today) { old, new in
            // Midnight: whoever was looking at today still is.
            guard selected == old else { return }
            selected = new
            month = thisMonth
        }
    }

    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : Theme.motion }

    /// The selected day is always one that can be seen.
    private func show(_ month: PrayerMonth) {
        guard !selected.hasPrefix(month.key) else { return }
        selected = month == thisMonth ? clock.today : month.key(of: month.dayCount)
    }

    // MARK: Parts

    private var topBar: some View {
        HStack {
            Text("History")
                .font(Theme.exactFont(size: 32 * min(type, 1.15), .semibold))
                .foregroundStyle(.white)
                .fixedSize()
                .capCentered(32)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: onClose) { RoundSymbol(name: "xmark", size: 42, symbol: 15) }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Close")
        }
        .padding(.leading, 4)
        .frame(height: 42)
        .padWindowButtons()
        .padding(.top, 1)
    }

    private func column(_ width: CGFloat) -> some View {
        let layout = RingLayout(.large, card: width)
        return VStack(spacing: 12) {
            boxes
            calendar(layout)
            dayCard(layout)
            note
        }
        .frame(width: width)
    }

    private func columns(_ width: CGFloat) -> some View {
        let layout = RingLayout(.large, card: (width - 14) / 2)
        return HStack(alignment: .top, spacing: 14) {
            calendar(layout)
            VStack(spacing: 12) {
                boxes
                dayCard(layout)
                note
            }
            .frame(width: layout.card)
        }
    }

    private func calendar(_ layout: RingLayout) -> some View {
        // The month on screen stays, also when its only prayers were just taken away.
        RingCalendar(months: thisMonth.since(min(start, month.key(of: 1))), month: $month, selected: $selected,
                     layout: layout, days: days)
    }

    private func days(of month: PrayerMonth) -> [CalendarDay] {
        month.days(start: start, clock: clock) { .these(records[$0]?.fard ?? []) }
    }

    @ViewBuilder
    private func dayCard(_ layout: RingLayout) -> some View {
        if let day = days(of: PrayerMonth(day: selected)).first(where: { $0.key == selected }) {
            DayCard(title: day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), note: "Tap to fix it",
                    day: day, clock: clock, layout: layout) { prayer in
                marks += 1
                withAnimation(motion) { onToggle(prayer, day.date) }
            }
        }
    }

    // MARK: Numbers

    private var numbers: MonthNumbers { MonthNumbers(month, records: records, clock: clock) }

    private var boxes: some View {
        let numbers = numbers
        let rank = StreakRank.earned(by: streak)
        return HStack(spacing: 8.6) {
            box("Prayers", spoken: "\(numbers.prayed) of \(numbers.possible) prayers") {
                Text("\(big(numbers.prayed))\(Text("/\(numbers.possible)").font(.system(size: 16 * min(type, 1.35), weight: .medium)).foregroundStyle(.white.opacity(0.66)))")
                    .contentTransition(rolling(numbers.prayed))
            }
            box(numbers.perfectDays == 1 ? "Perfect day" : "Perfect days",
                spoken: "\(numbers.perfectDays) perfect \(numbers.perfectDays == 1 ? "day" : "days")") {
                big(numbers.perfectDays).contentTransition(rolling(numbers.perfectDays))
            }
            box("Day streak", spoken: "\(StreakWords.number(streak)) day streak, \(rank.name) rank") {
                HStack(spacing: 0) {
                    let size = 26 * min(type, 1.35)
                    // Its light reaches further down than the numbers.
                    (streak == 0 ? RankPicture(smoke: size, lift: 0.085) : RankPicture(flame: rank, size: size))
                        .padding(.vertical, -6)
                        .offset(y: -0.5)
                    big(streak).contentTransition(rolling(streak))
                }
            }
        }
    }

    private func big(_ number: Int) -> Text {
        Text(StreakWords.number(number)).font(.system(size: 24 * min(type, 1.35), weight: .bold)).foregroundStyle(.white)
    }

    /// The digits roll to the new number, or fade with Reduce Motion.
    private func rolling(_ number: Int) -> ContentTransition {
        reduceMotion ? .opacity : .numericText(value: Double(number))
    }

    private func box(_ label: String, spoken: String, @ViewBuilder _ number: () -> some View) -> some View {
        VStack(spacing: 2) {
            number()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(height: 29 * min(type, 1.35))
            Text(label)
                .font(.system(size: 12.3 * min(type, 1.35), weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .frame(height: 16 * min(type, 1.35))
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .padding(.top, 9.8)
        .padding(.bottom, 15.5)
        .background(StreakCardBackground(corner: 21))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    // MARK: The last card

    private var note: some View {
        let note = MonthNote(numbers)
        let when = month.spoken(from: thisMonth)
        return HStack(spacing: 13.5) {
            MonthNoteIcon(note: note)
            VStack(alignment: .leading, spacing: 3) {
                Text(note.title(when))
                    .font(.system(size: 16 * type, weight: .bold))
                    .foregroundStyle(.white)
                if let detail = note.detail(when) {
                    Text(detail)
                        .font(.system(size: 13.3 * type, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 14.8)
        .padding(.trailing, 14)
        .padding(.vertical, 13)
        .background(StreakCardBackground(corner: 22))
        .accessibilityElement(children: .combine)
    }
}

/// The picture of the last card: the prayer it is about, or a sign of the same size.
private struct MonthNoteIcon: View {
    let note: MonthNote

    private let size: CGFloat = 44
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.29, style: .continuous) }

    var body: some View {
        Group {
            switch note {
            case .hardest(let prayer, _):
                PrayerTile(prayer: prayer, size: size).id(prayer)
            case .twoHardest(let first, _, let second, _):
                two(first, second).id([first, second])
            case .even:
                // Five bars of the same height, in the colours of the prayers.
                HStack(spacing: 2.6) {
                    ForEach(Prayer.allCases) { prayer in
                        Capsule().fill(trackerGradient(for: prayer)).frame(width: 4, height: 20)
                    }
                }
                .frame(width: size, height: size)
                .background(.white.opacity(0.11), in: shape)
            case .allPrayed:
                Tick(size: 18, line: 3)
                    .foregroundStyle(RingTone.onFull)
                    .frame(width: size, height: size)
                    .background(RingTone.full, in: shape)
            case .soon:
                MissingTile(size: size, hasPlus: false)
                    .overlay {
                        Image(systemName: "hourglass")
                            .font(.system(size: size * 0.36, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
            }
        }
        .transition(.opacity)
        .accessibilityHidden(true)
    }

    /// Both, the second in front, with a narrow gap around it.
    private func two(_ first: Prayer, _ second: Prayer) -> some View {
        let small = size * 0.66
        return ZStack(alignment: .bottomTrailing) {
            PrayerTile(prayer: first, size: small)
                .frame(width: size, height: size, alignment: .topLeading)
            RoundedRectangle(cornerRadius: small * 0.29 + 2, style: .continuous)
                .frame(width: small + 4, height: small + 4)
                .offset(x: 2, y: 2)
                .blendMode(.destinationOut)
            PrayerTile(prayer: second, size: small)
        }
        .compositingGroup()
    }
}

// MARK: - Sky

/// A quiet evening sky that goes over into the dark page behind the cards.
private struct HistorySky: View {
    /// The design's colours by height, on a screen 852 high.
    private static let stops: [Gradient.Stop] = [
        (0, 0x3B2249), (60, 0x45254F), (89, 0x4A2851), (117, 0x532C55), (148, 0x5A2C57), (167, 0x592C50),
        (201, 0x572B47), (229, 0x542A3F), (257, 0x512836), (285, 0x462432), (313, 0x3C1E2D), (341, 0x341D29),
        (369, 0x281922), (397, 0x211920), (425, 0x1E171A), (482, 0x1B1414), (510, 0x171310), (566, 0x15110D),
    ].map { Gradient.Stop(color: Color(hex: $1), location: $0 / 852) }

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.height / 852
            ZStack(alignment: .top) {
                LinearGradient(stops: Self.stops, startPoint: .top, endPoint: .bottom)
                // Lighter in the middle.
                Ellipse()
                    .fill(RadialGradient(colors: [Color(hex: 0xFCA469).opacity(0.15), Color(hex: 0xFCA469).opacity(0)],
                                         center: .center, startRadius: 0, endRadius: 190))
                    .frame(width: 380, height: 380)
                    .scaleEffect(x: proxy.size.width / 393, y: k)
                    .position(x: proxy.size.width / 2, y: 104 * k)
                StarField(count: 64, seed: 5, maxY: 1, opacity: 0.75,
                          textAreas: proxy.size.width > proxy.size.height ? Self.clearWide : Self.clear, size: 1.2)
                    .frame(height: 196 * k)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Status bar, title, and the numbers in the boxes.
    private static let clear = [
        CGRect(x: 0, y: 0, width: 1, height: 0.22), CGRect(x: 0.04, y: 0.30, width: 0.32, height: 0.24),
        CGRect(x: 0.05, y: 0.62, width: 0.90, height: 0.28),
    ]
    /// On its side the cards start right below the title.
    private static let clearWide = [
        CGRect(x: 0, y: 0, width: 0.30, height: 1), CGRect(x: 0.85, y: 0, width: 0.15, height: 1),
        CGRect(x: 0, y: 0.58, width: 1, height: 0.42),
    ]
}
