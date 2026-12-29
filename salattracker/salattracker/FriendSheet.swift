//
//  FriendSheet.swift
//  salattracker
//
//  One person: photo, rank and streak, the prayers of a day, and their months in rings.
//  Opened from their row, or from my own for my own days. Nothing can be changed here.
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
    @State private var month: PrayerMonth
    @State private var selected: String
    /// A friend's months fetched so far.
    @State private var loaded: [String: [String: DayPrayers]] = [:]
    @State private var hasFailed = false
    @State private var attempt = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    init(placed: PlacedEntry, name: String, myRecords: [String: DayRecord]?, now: Date, moment: PrayerMoment,
         isFriday: Bool = false, look: StreakLook, model: StreaksModel, onMark: @escaping (Prayer) -> Void) {
        self.placed = placed
        self.name = name
        self.myRecords = myRecords
        self.now = now
        self.moment = moment
        self.isFriday = isFriday
        self.look = look
        self.model = model
        self.onMark = onMark
        let today = placed.entry.today ?? DayKey.string(for: now)
        _month = State(initialValue: PrayerMonth(day: today))
        _selected = State(initialValue: today)
    }

    private var entry: StreakEntry { placed.entry }
    /// All days fetched so far.
    private var known: [String: DayPrayers] { loaded.values.reduce(into: [:]) { $0.merge($1) { $1 } } }
    /// A friend's own today: it can be tomorrow there already.
    private var today: String { entry.theirToday(mine: DayKey.string(for: now), known: known) }
    private var clock: PrayerClock {
        today == DayKey.string(for: now) && entry.sameClock != false ? PrayerClock(now: now, moment: moment)
                                                                    : PrayerClock(theirToday: today)
    }

    var body: some View {
        GeometryReader { proxy in
            let isWide = verticalSizeClass == .compact && !entry.isStreakOnly
            let width = min(proxy.size.width - 37, isWide ? 760 : 480)
            ScrollView {
                Group {
                    if entry.isStreakOnly {
                        VStack(spacing: 0) {
                            person
                            onlyStreak
                        }
                        .frame(width: width)
                    } else if isWide {
                        // Side by side on a phone on its side.
                        let layout = RingLayout(.small, card: (width - 14) / 2)
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 14) {
                                person
                                dayCard(layout)
                            }
                            .frame(width: layout.card)
                            calendar(layout).padding(.top, 50)
                        }
                    } else {
                        let layout = RingLayout(.small, card: width)
                        VStack(spacing: 0) {
                            person
                            dayCard(layout).padding(.top, 14)
                            calendar(layout).padding(.top, 11)
                        }
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .overlay(alignment: .top) { topButtons }
            // An iPad's window has no home bar that keeps the button off its edge.
            .safeAreaInset(edge: .bottom, spacing: 0) { action.padding(.bottom, Pad.isPad ? 16 : 0) }
        }
        .task(id: "\(month.key) \(attempt)") { await load() }
        .onChange(of: today) { old, new in
            // Midnight, here or there: whoever was looking at today still is.
            guard selected == old else { return }
            selected = new
            month = PrayerMonth(day: new)
        }
        .overlay(alignment: .bottom) { ProblemNote(model: model) }
        .confirms($parting, model) { dismiss() }
        .streakSheet(look, padHeight: entry.isStreakOnly ? 380 : hasButton ? 836 : 760)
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
            StreakAvatar(id: entry.id, name: entry.isYou ? name : entry.name, photo: entry.avatar, size: 80.5,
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
            HStack(spacing: 0) {
                if let badge = RankPicture(badge: entry.rank, size: 25 * min(type, 1.3)) { badge.padding(.trailing, 8) }
                Text(entry.rank.name)
                Text("·").foregroundStyle(StreakTone.subtle).padding(.horizontal, 8)
                (entry.streak == 0 ? RankPicture(smoke: flameSize, lift: 0.085) : RankPicture(flame: entry.rank, size: flameSize))
                    .padding(.vertical, -4)
                    .offset(y: -0.5)
                Text(StreakWords.days(entry.streak))
            }
            .font(.system(size: 15.5 * type, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(height: 24 * min(type, 1.3))
            .padding(.top, -1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(entry.rank.name) rank, \(StreakWords.number(entry.streak)) day streak, \(StreakWords.place(placed.place)) place")
        }
        .frame(maxWidth: .infinity)
    }

    private var flameSize: CGFloat { 24.5 * min(type, 1.3) }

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

    // MARK: A day

    @ViewBuilder
    private func dayCard(_ layout: RingLayout) -> some View {
        if let day = days(of: PrayerMonth(day: selected))?.first(where: { $0.key == selected }) ?? todayAlone {
            DayCard(title: day.isToday ? "Today" : day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                    note: "\(day.prayers.count) of 5 prayed", day: day, clock: clock, layout: layout)
        }
    }

    /// Known before the month is there.
    private var todayAlone: CalendarDay? {
        PrayerMonth(day: today).days(start: "", clock: clock) { _ in .these(entry.completedToday) }.first(where: \.isToday)
    }

    // MARK: Months

    private func calendar(_ layout: RingLayout) -> some View {
        RingCalendar(months: months, month: $month, selected: $selected, layout: layout, hasFailed: hasFailed,
                     onRetry: { hasFailed = false; attempt += 1 }, days: days)
            .onChange(of: month) { hasFailed = false }
    }

    /// Mine from my first prayer on. A friend's first one isn't known, but nobody has
    /// any from before the app.
    private var months: [PrayerMonth] {
        PrayerMonth(day: today).since(myRecords.map { $0.firstPrayerDay ?? clock.today } ?? "2026-01")
    }

    /// Nil until a friend's month is there.
    private func days(of month: PrayerMonth) -> [CalendarDay]? {
        guard let myRecords else {
            guard loaded[month.key] != nil else { return nil }
            let (known, today) = (known, today)
            return month.days(start: start(of: month), clock: clock) { key in
                entry.prayers(on: key, today: today, known: known)
            }
        }
        return month.days(start: myRecords.firstPrayerDay ?? clock.today, clock: clock) { .these(myRecords[$0]?.fard ?? []) }
    }

    /// The first day that can count as missed. A friend's isn't known: with nothing in
    /// the month before, it is their first prayer in this one.
    private func start(of month: PrayerMonth) -> String {
        guard loaded[month.moved(by: -1).key]?.isEmpty ?? true else { return "" }
        return loaded[month.key]?.filter { $0.value.count > 0 }.keys.min() ?? clock.today
    }

    private func load() async {
        guard myRecords == nil, !entry.isStreakOnly else { return }
        let shown = month
        do {
            // The month before first, or the days before a friend's start would turn
            // from missed to faint. It is also the one they may look at next.
            for month in [shown.moved(by: -1), shown] where loaded[month.key] == nil {
                let days = try await model.days(of: entry.id, in: month)
                withAnimation(.easeOut(duration: 0.2)) { loaded[month.key] = days }
            }
        } catch {
            if !Task.isCancelled { hasFailed = true }
        }
    }

    // MARK: Nudge

    private var hasButton: Bool {
        switch RowAction(for: entry, at: moment) {
        case .nudge, .mark, .nudged: true
        case .prayed, .none: false
        }
    }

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
        .frame(maxWidth: 480)
        .padding(.horizontal, 18.5)
        .padding(.top, 8)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity)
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
        StreakButtonStyle(isGold: isGold, width: .infinity, height: 52, size: 17)
    }
}
