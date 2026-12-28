//
//  RingCalendar.swift
//  salattracker
//
//  A month in rings and the card with the five prayers of one day. The History page and
//  a friend's sheet show the same two: larger in History, where a tap also marks a
//  prayer, and only to look at for a friend.
//

import SwiftUI

/// Colours of the calendar. Green is prayed, white is not, and there are no others to
/// remember.
enum RingTone {
    static let green = Color(hex: 0x3DDC97)
    static let rest = Color.white.opacity(0.20)
    static let onFull = Color(hex: 0x06281A)
    static let today = Color(hex: 0xFFCF7A)
    static let faint = Color.white.opacity(0.34)
    static let full = LinearGradient(colors: [Color(hex: 0x55E8AC), Color(hex: 0x1FAE78)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
}

// MARK: - Sizes

/// The sizes of the design, for a card as wide as on a 393 wide screen, made to fit.
struct RingLayout: Equatable {
    enum Size { case large, small }

    let card: CGFloat
    let ring: CGFloat
    let row: CGFloat
    let line: CGFloat
    let number: CGFloat
    let top: CGFloat
    let aboveDays: CGFloat
    let belowDays: CGFloat
    let tile: CGFloat

    init(_ size: Size, card: CGFloat) {
        // Only an iPad gets near the largest.
        let k = min(1.8, max(0.8, card / 356))
        self.card = card
        ring = (size == .large ? 40 : 33) * k
        row = (size == .large ? 49 : 41) * k
        line = (size == .large ? 4 : 3.7) * k
        number = (size == .large ? 16 : 14) * k
        top = size == .large ? 14 : 12
        aboveDays = size == .large ? 3 : 0
        belowDays = size == .large ? 9.5 : 6
        tile = (size == .large ? 48 : 44) * max(min(1.15, k), 0.8 * k)
    }

    /// The seven columns don't quite reach the card's edges.
    var column: CGFloat { (card - 15) / 7 }
    /// The white circle around the selected day.
    var selected: CGFloat { ring * 1.225 }
}

// MARK: - Calendar

struct RingCalendar: View {
    /// Oldest first, up to this month.
    let months: [PrayerMonth]
    @Binding var month: PrayerMonth
    @Binding var selected: String
    let layout: RingLayout
    /// Nil while a month isn't known yet.
    let days: (PrayerMonth) -> [CalendarDay]?
    var hasFailed = false
    var onRetry: () -> Void = {}

    @State private var page: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    init(months: [PrayerMonth], month: Binding<PrayerMonth>, selected: Binding<String>, layout: RingLayout,
         hasFailed: Bool = false, onRetry: @escaping () -> Void = {}, days: @escaping (PrayerMonth) -> [CalendarDay]?) {
        self.months = months
        _month = month
        _selected = selected
        self.layout = layout
        self.hasFailed = hasFailed
        self.onRetry = onRetry
        self.days = days
        _page = State(initialValue: month.wrappedValue.key)
    }

    private var index: Int { months.firstIndex { $0.key == month.key } ?? months.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            weekdays.padding(.top, layout.aboveDays + 9)
            pages.padding(.top, layout.aboveDays)
        }
        .padding(.top, layout.top)
        .padding(.bottom, layout.belowDays)
        .frame(width: layout.card)
        .background(StreakCardBackground(corner: 22))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onChange(of: page) { _, key in
            guard let new = months.first(where: { $0.key == key }), new != month else { return }
            withAnimation(motion) { month = new }
        }
        .onChange(of: month) { _, new in
            if page != new.key { withAnimation(reduceMotion ? nil : Theme.motion) { page = new.key } }
            AccessibilityNotification.Announcement(new.title).post()
        }
    }

    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : Theme.motion }

    // MARK: Above the days

    private var header: some View {
        HStack(spacing: 6) {
            arrow("chevron.left", "Previous month", to: index - 1)
            Text(month.title)
                .font(.system(size: 17 * min(type, 1.5), weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            arrow("chevron.right", "Next month", to: index + 1)
        }
        .padding(.horizontal, 14)
    }

    private func arrow(_ symbol: String, _ label: String, to new: Int) -> some View {
        let isOpen = months.indices.contains(new)
        return Button {
            if isOpen { withAnimation(motion) { month = months[new] } }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(isOpen ? 1 : 0.4))
                .offset(x: symbol.hasSuffix("left") ? -1 : 1)
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.11), in: Circle())
                .padding(6)
                .contentShape(Rectangle())
                .padding(-6)
        }
        .buttonStyle(PressableStyle())
        .disabled(!isOpen)
        .accessibilityLabel(label)
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(Array(month.weekdays.enumerated()), id: \.offset) { _, name in
                Text(name)
                    .font(.system(size: 12.3 * min(type, 1.35), weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: layout.column)
            }
        }
        .frame(height: 16 * min(type, 1.35))
        .accessibilityHidden(true)
    }

    // MARK: Days

    /// The months side by side, so they follow the finger.
    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(months) { month in
                    let isShown = month == self.month
                    grid(month)
                        .frame(width: layout.card, height: height, alignment: .top)
                        .accessibilityHidden(!isShown)
                        .allowsHitTesting(isShown)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .scrollDisabled(months.count < 2)
        .frame(width: layout.card, height: height)
        // Room for the white circle in the first and last week.
        .padding(.vertical, -edge)
        .overlay { if days(month) == nil { waiting } }
    }

    private let edge: CGFloat = 2
    private var height: CGFloat { CGFloat(month.weeks) * layout.row + 2 * edge }

    private func grid(_ month: PrayerMonth) -> some View {
        let days = days(month)
        return VStack(spacing: 0) {
            ForEach(0..<month.weeks, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let number = week * 7 + column + 1 - month.leadingBlanks
                        ZStack {
                            if (1...month.dayCount).contains(number) {
                                if let day = days?[number - 1] {
                                    cell(day)
                                } else {
                                    DayNumber(number: number, size: layout.number, color: RingTone.faint)
                                }
                            }
                        }
                        .frame(width: layout.column, height: layout.row)
                    }
                }
            }
        }
        .padding(.vertical, edge)
    }

    @ViewBuilder
    private func cell(_ day: CalendarDay) -> some View {
        let isSelected = day.key == selected
        if day.isFuture {
            DayRing(day: day, isSelected: false, layout: layout)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.spoken)
        } else {
            Button { withAnimation(motion) { selected = day.key } } label: {
                DayRing(day: day, isSelected: isSelected, layout: layout)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day.spoken)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint(isSelected ? "" : "Shows its prayers")
            .accessibilityAction { selected = day.key }
        }
    }

    @ViewBuilder
    private var waiting: some View {
        if hasFailed {
            VStack(spacing: 10) {
                Text("Can't load this month.").foregroundStyle(.white)
                Button("Try Again", action: onRetry).foregroundStyle(StreakTone.goldText)
            }
            .font(.system(size: 14.5 * type, weight: .semibold))
            .padding(18)
            .background(Color(hex: 0x2A201F), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            ProgressView().tint(.white)
        }
    }
}

private struct DayNumber: View {
    let number: Int
    let size: CGFloat
    let color: Color

    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        Text("\(number)")
            .font(.system(size: size * min(type, 1.2), weight: .bold))
            .foregroundStyle(color)
    }
}

/// A day: its number in a ring of five parts, or in a green circle when all are prayed.
struct DayRing: View {
    let day: CalendarDay
    let isSelected: Bool
    let layout: RingLayout

    var body: some View {
        ZStack {
            picture.opacity(day.isBeforeStart && !day.isPerfect ? 0.45 : 1)
            DayNumber(number: day.number, size: layout.number, color: ink)
            if isSelected {
                Circle().strokeBorder(.white, lineWidth: 2)
                    .frame(width: layout.selected, height: layout.selected)
                    .transition(.opacity)
            }
        }
        .frame(width: layout.ring, height: layout.ring)
    }

    @ViewBuilder
    private var picture: some View {
        switch day.face {
        case .number:
            EmptyView()
        case .full:
            Circle().fill(RingTone.full).transition(.opacity)
        case .parts(let parts):
            PrayerRing(prayed: Set(zip(Prayer.allCases, parts).filter { $0.1 }.map { $0.0 }),
                       radius: radius, line: layout.line, color: RingTone.green, rest: RingTone.rest,
                       gap: layout.line * 0.42)
                .transition(.opacity)
        case .share(let count):
            // Without gaps: the length is how many, and it doesn't say which.
            ZStack {
                Circle().stroke(RingTone.rest, lineWidth: layout.line)
                Circle()
                    .trim(from: 0, to: CGFloat(count) / 5)
                    .rotation(.degrees(-90))
                    .stroke(RingTone.green, style: StrokeStyle(lineWidth: layout.line, lineCap: .butt))
            }
            .frame(width: radius * 2, height: radius * 2)
            .transition(.opacity)
        }
    }

    private var radius: CGFloat { (layout.ring - layout.line) / 2 }

    private var ink: Color {
        switch day.face {
        case .full: RingTone.onFull
        case .number: RingTone.faint
        case .parts, .share: day.isToday ? RingTone.today : .white.opacity(day.isBeforeStart ? 0.5 : 1)
        }
    }
}

// MARK: - The prayers of a day

/// The card with one day's five prayers.
struct DayCard: View {
    let title: String
    let note: String
    let day: CalendarDay
    let clock: PrayerClock
    let layout: RingLayout
    /// Nil for a day that can only be looked at.
    var onToggle: ((Prayer) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            // Side by side, or below each other in large text.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    titleText.fixedSize()
                    Spacer(minLength: 0)
                    noteText.fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    titleText.minimumScaleFactor(0.6)
                    noteText.minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .lineLimit(1)
            .padding(.horizontal, 19)
            if let prayed = day.prayers.prayed {
                HStack(spacing: 0) {
                    ForEach(Prayer.allCases) { prayer in
                        tile(prayer, isPrayed: prayed.contains(prayer))
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 10.5)
                .padding(.top, 13)
            } else {
                onlyTheNumber.padding(.top, 13)
            }
        }
        .padding(.top, 15)
        .padding(.bottom, 13)
        .frame(width: layout.card)
        .background(StreakCardBackground(corner: 22))
    }

    private var titleText: some View {
        Text(title)
            .font(.system(size: 17 * type, weight: .bold))
            .foregroundStyle(.white)
            .contentTransition(.opacity)
            .accessibilityAddTraits(.isHeader)
    }

    private var noteText: some View {
        Text(note)
            .font(.system(size: 13.3 * type, weight: .semibold))
            .foregroundStyle(.white.opacity(0.72))
            .contentTransition(.opacity)
    }

    // MARK: A prayer

    @ViewBuilder
    private func tile(_ prayer: Prayer, isPrayed: Bool) -> some View {
        let isAhead = !isPrayed && !clock.hasCome(prayer, on: day.key)
        let name = prayer.shortDisplayName(friday: IslamicDay.isFriday(day.date, in: .current))
        let content = VStack(spacing: 7.5) {
            box(prayer, isPrayed: isPrayed, isAhead: isAhead)
            Text(name)
                // All five grow alike: more, and the longest names wouldn't fit.
                .font(.system(size: 12.4 * min(type, 1.22), weight: .bold))
                .foregroundStyle(.white.opacity(isAhead ? 0.42 : 0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        if let onToggle {
            Button { onToggle(prayer) } label: { content.contentShape(Rectangle()) }
                .buttonStyle(PressableStyle())
                .disabled(isAhead)
                .accessibilityLabel("\(name), \(isPrayed ? "prayed" : isAhead ? "upcoming" : "not prayed")")
                .accessibilityHint(isAhead ? "" : isPrayed ? "Takes the mark away" : "Marks it as prayed")
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), \(isPrayed ? "prayed" : isAhead ? "upcoming" : "not prayed")")
        }
    }

    private func box(_ prayer: Prayer, isPrayed: Bool, isAhead: Bool) -> some View {
        ZStack {
            if isPrayed || isAhead {
                PrayerTile(prayer: prayer, size: layout.tile)
                    .saturation(isAhead ? 0.9 : 1)
                    .opacity(isAhead ? 0.5 : 1)
                    .overlay(alignment: .bottomTrailing) {
                        if isPrayed { CheckBadge(size: layout.tile * 0.435).offset(x: layout.tile * 0.105, y: layout.tile * 0.1) }
                    }
                    .transition(change)
            } else {
                MissingTile(size: layout.tile, hasPlus: onToggle != nil).transition(change)
            }
        }
        .frame(width: layout.tile, height: layout.tile)
    }

    private var change: AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity) }

    // MARK: Only the number

    /// As many checks as were prayed, without the names: which ones isn't known.
    private var onlyTheNumber: some View {
        VStack(spacing: 7.5) {
            HStack(spacing: 0) {
                ForEach(0..<Prayer.allCases.count, id: \.self) { index in
                    Group {
                        if index < day.prayers.count {
                            Tick(size: layout.tile * 0.36, line: 2.6)
                                .foregroundStyle(RingTone.green)
                                .frame(width: layout.tile, height: layout.tile)
                                .background(RingTone.green.opacity(0.16),
                                            in: RoundedRectangle(cornerRadius: layout.tile * 0.29, style: .continuous))
                        } else {
                            MissingTile(size: layout.tile, hasPlus: false)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 10.5)
            Text("Only how many is shared, not which ones.")
                .font(.system(size: 13 * type, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 19)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Only how many is shared, not which ones.")
        .transition(.opacity)
    }
}

/// The app's icon for a prayer on its own colours.
struct PrayerTile: View {
    let prayer: Prayer
    let size: CGFloat

    var body: some View {
        Image(systemName: trackerSymbol(for: prayer))
            .font(.system(size: size * 0.41, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(trackerGradient(for: prayer), in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
    }
}

/// An empty place, with a plus where it can be filled.
struct MissingTile: View {
    let size: CGFloat
    let hasPlus: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
            .inset(by: 0.9)
            .stroke(.white.opacity(0.62), style: StrokeStyle(lineWidth: 1.8, dash: [6.2, 4.3], dashPhase: 3))
            .overlay {
                if hasPlus {
                    Image(systemName: "plus").font(.system(size: size * 0.33, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .frame(width: size, height: size)
    }
}

private struct CheckBadge: View {
    let size: CGFloat

    var body: some View {
        Tick(size: size * 0.44, line: size * 0.09)
            .foregroundStyle(Color(hex: 0x06281A))
            .frame(width: size, height: size)
            .background(Color(hex: 0x36CE8E), in: Circle())
            .padding(2)
            .background(Color(hex: 0x1D1815), in: Circle())
            .padding(-2)
    }
}
