//
//  FriendSheet.swift
//  salattracker
//
//  One person: photo, rank, streak and place, today's prayers, and a month calendar.
//  Opened from their row, or from my own for my own days.
//

import SwiftUI

struct FriendSheet: View {
    let placed: PlacedEntry
    /// Above the photo's name: my display name on my own sheet.
    let name: String
    /// My own days; nil for a friend, whose months come from the server.
    let myRecords: [String: DayRecord]?
    let now: Date
    let moment: PrayerMoment
    var isFriday = false
    let look: StreakLook
    @ObservedObject var model: StreaksModel
    let onMark: (Prayer) -> Void

    @State private var parting: Parting?
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    private var entry: StreakEntry { placed.entry }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                person
                if entry.isStreakOnly {
                    onlyStreak
                } else {
                    TodayTiles(prayed: entry.completedToday, moment: moment, now: now, isFriday: isFriday)
                        .padding(.top, 21)
                    MonthCalendar(id: entry.id, records: myRecords, now: now, model: model)
                        .padding(.top, 19)
                }
            }
            .padding(.horizontal, 18.5)
            .padding(.top, 24)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .top) { topButtons }
        .safeAreaInset(edge: .bottom, spacing: 0) { action }
        .overlay(alignment: .bottom) { ProblemNote(model: model) }
        .confirms($parting, model) { dismiss() }
        .streakSheet(look)
    }

    private var topButtons: some View {
        HStack {
            CloseButton { dismiss() }
            Spacer()
            if !entry.isYou {
                Menu {
                    PartingButtons(friend: entry) { parting = $0 }
                } label: {
                    RoundSymbol(name: "ellipsis", symbol: 16)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .padding(-3)
                .accessibilityLabel("More")
            }
        }
        .padding(.horizontal, 19)
        .padding(.top, 23)
    }

    // MARK: Who

    private var person: some View {
        VStack(spacing: 0) {
            StreakAvatar(id: entry.id, name: entry.isYou ? name : entry.name, photo: entry.avatar, size: 89,
                         edge: StreakLook.of(entry.rank).glow.mixed(0.30, .white).color, line: 3)
            Text(name)
                .font(Theme.exactFont(size: 30 * min(type, 1.3), .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .capCentered(30)
                .padding(.top, -3)
                .padding(.horizontal, 8)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 9) {
                if let badge = RankPicture(badge: entry.rank, size: 25) { badge }
                Text("\(entry.rank.name)  ·  \(StreakWords.number(entry.streak)) day streak  \(Text("·  \(StreakWords.place(placed.place))").foregroundStyle(StreakTone.subtle))")
                    .font(.system(size: 15.5 * type, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.top, -1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(entry.rank.name) rank, \(StreakWords.number(entry.streak)) day streak, \(StreakWords.place(placed.place)) place")
        }
        .frame(maxWidth: .infinity)
    }

    private var onlyStreak: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.fill").font(.system(size: 22, weight: .semibold))
            Text("\(entry.name) shares only the streak, not each prayer.")
                .font(.system(size: 15 * type, weight: .medium))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(StreakTone.subtle)
        .padding(.horizontal, 24)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .background(StreakCardBackground())
        .padding(.top, 26)
    }

    // MARK: Nudge

    @ViewBuilder
    private var action: some View {
        Group {
            switch RowAction(for: entry, at: moment) {
            case .nudge(let prayer):
                Button { Task { await model.nudge(entry.id, for: prayer) } } label: {
                    Label("Nudge for \(prayer.shortDisplayName(friday: isFriday))", systemImage: "bell")
                }
                .buttonStyle(wide(isGold: true))
            case .mark(let prayer):
                Button("Mark \(prayer.shortDisplayName(friday: isFriday))") { onMark(prayer) }
                    .buttonStyle(wide(isGold: true))
            case .nudged:
                Button("Nudged") {}
                    .buttonStyle(wide(isGold: false))
                    .disabled(true)
                    .opacity(0.7)
            case .prayed, .none:
                EmptyView()
            }
        }
        .padding(.horizontal, 23)
        .padding(.top, 8)
        .padding(.bottom, 7)
        // On a small phone the month goes on below the button: it fades out there.
        .background(alignment: .bottom) {
            LinearGradient(stops: [.init(color: look.sheetBottom.opacity(0), location: 0),
                                   .init(color: look.sheetBottom, location: 0.45)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.top, -14)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func wide(isGold: Bool) -> StreakButtonStyle {
        StreakButtonStyle(isGold: isGold, width: .infinity, height: 54, size: 17.5)
    }
}

// MARK: - Today

/// The day's five prayers with the app's prayer icons.
private struct TodayTiles: View {
    let prayed: Set<Prayer>
    let moment: PrayerMoment
    let now: Date
    let isFriday: Bool

    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Prayer.allCases) { prayer in
                let isDone = prayed.contains(prayer)
                let isNow = moment.current == prayer
                VStack(spacing: 7) {
                    Image(systemName: trackerSymbol(for: prayer))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 46.5, height: 46.5)
                        .background(trackerGradient(for: prayer), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .opacity(isDone || isNow ? 1 : hasBegun(prayer) ? 0.75 : 0.45)
                        .overlay {
                            if isNow {
                                RoundedRectangle(cornerRadius: 16.5, style: .continuous)
                                    .strokeBorder(Color(hex: 0xFFC464), lineWidth: 2)
                                    .padding(-4.5)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if isDone {
                                Tick(size: 8.8, line: 1.8)
                                    .foregroundStyle(Color(hex: 0x0C3322))
                                    .frame(width: 19, height: 19)
                                    .background(StreakTone.good, in: Circle())
                                    .padding(2)
                                    .background(StreakLook.page.color, in: Circle())
                                    .offset(x: 6.5, y: 6)
                            }
                        }
                    Text(prayer.shortDisplayName(friday: isFriday))
                        .font(.system(size: 13 * type, weight: isNow ? .bold : .semibold))
                        .foregroundStyle(isNow ? StreakTone.goldText : .white.opacity(isDone || hasBegun(prayer) ? 0.88 : 0.45))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(prayer.shortDisplayName(friday: isFriday)), \(isDone ? "prayed" : isNow ? "not yet, now" : hasBegun(prayer) ? "not prayed" : "upcoming")")
            }
        }
        .padding(.horizontal, -1.5)
    }

    private func hasBegun(_ prayer: Prayer) -> Bool {
        switch moment {
        case .current(let current, _): prayer.order <= current.order
        case .afterFajr: prayer == .fajr
        case .beforeFajr, .unknown: false
        }
    }
}

private extension Prayer {
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

// MARK: - A month

/// Green for all five, orange for one missed, red for more.
private struct MonthCalendar: View {
    let id: String
    let records: [String: DayRecord]?
    let now: Date
    let model: StreaksModel

    @State private var month: PrayerMonth
    /// The months fetched so far.
    @State private var loaded: [String: [String: Int]] = [:]
    @State private var hasFailed = false
    @State private var attempt = 0
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    init(id: String, records: [String: DayRecord]?, now: Date, model: StreaksModel) {
        self.id = id
        self.records = records
        self.now = now
        self.model = model
        _month = State(initialValue: PrayerMonth(containing: now))
    }

    private var isLatest: Bool { !month.isBefore(PrayerMonth(containing: now)) }

    var body: some View {
        VStack(spacing: 0) {
            header
            weekdays.padding(.top, 10)
            days.padding(.top, 5)
            legend.padding(.top, 13)
        }
        .task(id: "\(month.key) \(attempt)") { await load() }
    }

    private var header: some View {
        HStack {
            arrow("chevron.left", "Previous month") { month = month.moved(by: -1) }
            Spacer()
            Text(month.title)
                .font(.system(size: 15.5 * type, weight: .bold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            arrow("chevron.right", "Next month") { month = month.moved(by: 1) }
                .disabled(isLatest)
                .opacity(isLatest ? 0.35 : 1)
        }
        .frame(height: 20 * type)
        .padding(.horizontal, -11)
    }

    private func arrow(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            hasFailed = false
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(Array(month.weekdays.enumerated()), id: \.offset) { _, name in
                Text(name)
                    .font(.system(size: 12 * type, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var days: some View {
        let counts = counts(of: month)
        let start = start
        let today = DayKey.string(for: now)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6.5), count: 7), spacing: 6) {
            // The places before the 1st count down from 0.
            ForEach((1 - month.leadingBlanks)...month.dayCount, id: \.self) { day in
                if day < 1 {
                    Color.clear.frame(height: 40)
                } else {
                    let mark = counts == nil && month.key(of: day) != today ? .blank
                        : month.mark(day, counts: counts ?? [:], start: start, today: today)
                    cell(day, mark, count: counts?[month.key(of: day)] ?? 0)
                }
            }
        }
        // As high as the longest month, so nothing below moves from month to month.
        .frame(minHeight: 5 * 46 - 6, alignment: .top)
        .overlay {
            if counts == nil {
                if hasFailed {
                    VStack(spacing: 10) {
                        Text("Can't load this month.").foregroundStyle(.white)
                        Button("Try Again") { hasFailed = false; attempt += 1 }.foregroundStyle(StreakTone.goldText)
                    }
                    .font(.system(size: 14.5 * type, weight: .semibold))
                    .padding(18)
                    .background(Color(hex: 0x2A201F), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
    }

    private func cell(_ day: Int, _ mark: PrayerMonth.Mark, count: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let isToday = month.key(of: day) == DayKey.string(for: now)
        return Text("\(day)")
            .font(.system(size: 14.5, weight: mark == .blank ? .semibold : .bold))
            .foregroundStyle(ink(mark))
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background {
                switch mark {
                case .all: shape.fill(Theme.accent.opacity(0.88))
                case .missedOne: shape.fill(Color(hex: 0xF5A83C))
                case .missedMore: shape.fill(Color(hex: 0xF2695C))
                case .today: shape.fill(.white.opacity(0.10))
                case .blank: EmptyView()
                }
            }
            .overlay { if isToday { shape.strokeBorder(Color(hex: 0xFFC464), lineWidth: 2) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(day, mark, count: count))
    }

    private func ink(_ mark: PrayerMonth.Mark) -> Color {
        switch mark {
        case .all: Color(hex: 0x0B3B29)
        case .missedOne: Color(hex: 0x4A2A02)
        case .missedMore: Color(hex: 0x4F0F0B)
        case .today: .white
        case .blank: .white.opacity(0.38)
        }
    }

    private func spoken(_ day: Int, _ mark: PrayerMonth.Mark, count: Int) -> String {
        let date = month.date(of: day).formatted(.dateTime.month(.wide).day())
        return mark == .blank ? date : "\(date), \(count) of 5 prayed"
    }

    private var legend: some View {
        HStack(spacing: 16) {
            key(Theme.accent.opacity(0.88), "All 5")
            key(Color(hex: 0xF5A83C), "Missed 1")
            key(Color(hex: 0xF2695C), "Missed more")
        }
        .accessibilityHidden(true)
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 10.5, height: 10.5)
            Text(text).font(.system(size: 12 * type, weight: .semibold)).foregroundStyle(StreakTone.subtle)
        }
    }

    // MARK: Data

    private func counts(of month: PrayerMonth) -> [String: Int]? {
        guard let records else { return loaded[month.key] }
        return records.filter { $0.key.hasPrefix(month.key) }.mapValues(\.fard.count)
    }

    /// The first day that can count as missed. Mine is my first record. A friend's isn't
    /// known: with nothing in the month before, it is their first prayer in this one.
    private var start: String? {
        if let records { return records.filter(\.value.countsForStreak).keys.min() ?? "9999" }
        guard loaded[month.moved(by: -1).key]?.isEmpty ?? true else { return nil }
        return loaded[month.key]?.filter { $0.value > 0 }.keys.min() ?? "9999"
    }

    private func load() async {
        guard records == nil else { return }
        let shown = month
        do {
            // The month before first, or the days before a friend's start would turn
            // from red to blank.
            let before = shown.moved(by: -1)
            if loaded[before.key] == nil {
                let counts = try await model.counts(of: id, in: before)
                loaded[before.key] = counts
            }
            if loaded[shown.key] == nil {
                let counts = try await model.counts(of: id, in: shown)
                withAnimation(.easeOut(duration: 0.2)) { loaded[shown.key] = counts }
            }
        } catch {
            if !Task.isCancelled { hasFailed = true }
        }
    }
}
