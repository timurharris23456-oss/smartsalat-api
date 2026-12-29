//
//  SalatStreaksView.swift
//  salattracker
//
//  The SalatStreaks tab: my streak on its way to the next rank, my week, and how my
//  friends and I are doing with the prayer that is on now. `SalatStreaksView` connects
//  the page to the app; `StreaksPage` draws it from plain values.
//

import Combine
import SwiftUI
import UIKit

struct SalatStreaksView: View {
    @ObservedObject var store: PrayerStore
    @ObservedObject var auth: AuthManager
    /// False while something covers the page.
    var isUncovered = true
    /// True while the page shouldn't start anything of its own, such as during the tour.
    var isBusy = false

    @EnvironmentObject private var deepLink: DeepLinkRouter
    @StateObject private var model: StreaksModel
    @State private var now = Date()
    @ObservedObject private var connection = Connection.shared
    @Environment(\.scenePhase) private var scenePhase

    init(store: PrayerStore, auth: AuthManager, isUncovered: Bool = true, isBusy: Bool = false) {
        self.store = store
        self.auth = auth
        self.isUncovered = isUncovered
        self.isBusy = isBusy
        _model = StateObject(wrappedValue: StreaksModel(service: auth, account: auth.username ?? "") { [weak store, weak auth] in
            guard let store, let auth else { return }
            LeaderboardSnapshot.publish(me: .me(store: store, auth: auth), friends: $0)
        })
    }

    var body: some View {
        StreaksPage(
            records: store.records,
            now: now,
            moment: PrayerMoment(now: now, times: store.todayTimes, sunrise: store.sunrise,
                                 tomorrowFajr: store.tomorrowFajr),
            isFriday: IslamicDay.isFriday(now, in: store.displayTimeZone),
            model: model,
            myName: auth.displayName ?? "You",
            myPhoto: auth.avatarData,
            myCode: auth.friendCode,
            myAccount: auth.username,
            myPrivacy: auth.shownPrivacy ?? .full,
            memory: StreakMemory(account: auth.username ?? ""),
            isUncovered: isUncovered,
            isBusy: isBusy,
            opensFriends: $deepLink.openAddFriend,
            onMark: mark
        )
        // Fresh friends whenever the page is opened or come back to.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            moveOn()
            await model.load()
        }
        // The time, at the start of every minute: also when a new day begins.
        .task(id: scenePhase == .active) {
            while scenePhase == .active, !Task.isCancelled {
                let wait = 60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
                try? await Task.sleep(for: .seconds(wait + 0.05))
                if !Task.isCancelled { moveOn(isTicking: true) }
            }
        }
        // While the list is an old one, for as long as the page is open.
        .task(id: scenePhase == .active && model.note != nil) {
            while scenePhase == .active, model.note != nil, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { await model.load(isQuiet: true) }
            }
        }
        .onChange(of: connection.returns) { Task { await model.load() } }
    }

    private func moveOn(isTicking: Bool = false) {
        let date = Date()
        let isNewDay = DayKey.string(for: date) != DayKey.string(for: now)
        store.tick(now: date)
        now = date
        if isNewDay {
            Task { await model.dayChanged() }
        } else if isTicking, Calendar.current.component(.minute, from: date) % 30 == 0 {
            // It may be midnight where a friend is.
            Task { await model.load(isQuiet: true) }
        }
    }

    /// The same as on the prayer page, but only ever on, never off again.
    private func mark(_ prayer: Prayer) {
        guard !store.record(for: now).fard.contains(prayer) else { return }
        store.toggleFard(prayer, on: now)
    }
}

private extension StreakEntry {
    static func me(store: PrayerStore, auth: AuthManager) -> StreakEntry {
        StreakEntry(id: "you", name: "You", streak: store.streak,
                    completedToday: store.record(for: Date()).fard, isYou: true, avatar: auth.avatarData,
                    privacy: auth.shownPrivacy ?? .full, account: auth.username)
    }
}

// MARK: - Page

struct StreaksPage: View {
    let records: [String: DayRecord]
    let now: Date
    let moment: PrayerMoment
    var isFriday = false
    @ObservedObject var model: StreaksModel
    let myName: String
    let myPhoto: Data?
    let myCode: String?
    let myAccount: String?
    let myPrivacy: FriendPrivacy
    let memory: StreakMemory
    var isUncovered = true
    var isBusy = false
    @Binding var opensFriends: Bool
    /// Only for the previews: opens a sheet, or scrolled up.
    var opening: PageSheet?
    var startsSmall = false
    let onMark: (Prayer) -> Void

    enum PageSheet: Identifiable, Equatable {
        case friends, ranks, person(String)

        var id: String {
            switch self {
            case .friends: "friends"
            case .ranks: "ranks"
            case .person(let id): "person \(id)"
            }
        }
    }

    /// My streak as the page shows it, which can be a moment behind (`StreakMoment`).
    @State private var shown: MyStreak
    @State private var scroll = StreaksScroll()
    @State private var listHeight: CGFloat = 0
    @State private var sheet: PageSheet?
    @State private var newRank: StreakRank?
    @State private var parting: Parting?
    @State private var marks = 0
    @State private var isOnScreen = false
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    init(records: [String: DayRecord], now: Date, moment: PrayerMoment, isFriday: Bool = false,
         model: StreaksModel, myName: String, myPhoto: Data?, myCode: String?, myAccount: String? = nil,
         myPrivacy: FriendPrivacy = .full, memory: StreakMemory,
         isUncovered: Bool = true, isBusy: Bool = false, opensFriends: Binding<Bool>,
         opening: PageSheet? = nil, startsSmall: Bool = false, onMark: @escaping (Prayer) -> Void) {
        self.records = records
        self.now = now
        self.moment = moment
        self.isFriday = isFriday
        self.model = model
        self.myName = myName
        self.myPhoto = myPhoto
        self.myCode = myCode
        self.myAccount = myAccount
        self.myPrivacy = myPrivacy
        self.memory = memory
        self.isUncovered = isUncovered
        self.isBusy = isBusy
        _opensFriends = opensFriends
        self.opening = opening
        self.startsSmall = startsSmall
        self.onMark = onMark
        _shown = State(initialValue: StreakMoment.opening(
            MyStreak(records: records, now: now), before: .beforeToday(records: records, now: now),
            hasLitUp: memory.hasLitUp(on: DayKey.string(for: now))))
    }

    private var current: MyStreak { MyStreak(records: records, now: now) }
    private var today: String { DayKey.string(for: now) }
    private var look: StreakLook { .of(shown) }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let layout = StreaksLayout(
                size: CGSize(width: proxy.size.width + insets.leading + insets.trailing,
                             height: proxy.size.height + insets.top + insets.bottom),
                top: insets.top, bottom: insets.bottom, type: min(1.6, type),
                pins: verticalSizeClass != .compact)
            ZStack(alignment: .topLeading) {
                StreakSky(look: look, layout: layout, scroll: scroll)
                StreakHero(mine: shown, layout: layout, scroll: scroll, isLive: isLive, reduceMotion: reduceMotion)
                // On top of the ring, whose small marks reach down to the line below it.
                // It has exactly the free space, however far the sky and the hero reach.
                list(layout)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                StreaksTopBar(layout: layout, scroll: scroll, requests: model.requests.count) { sheet = .friends }
                    .frame(width: layout.size.width)
                    .ignoresSafeArea()
                SmallCardButton(layout: layout, scroll: scroll, label: shown.spoken) { sheet = .ranks }
            }
            .coordinateSpace(name: Self.space)
        }
        // Darker behind a sheet than iOS makes it, so the sheet's own colours stand out.
        .overlay {
            Color.black.opacity(sheet == nil ? 0 : 0.36).ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.3), value: sheet)
        }
        .background(StreakLook.page.color.ignoresSafeArea())
        .overlay(alignment: .bottom) { if sheet == nil { ProblemNote(model: model) } }
        .dynamicTypeSize(...SkyTone.largestType)
        .sensoryFeedback(.impact(weight: .light), trigger: marks)
        .sheet(item: $sheet, content: content)
        .fullScreenCover(item: $newRank) { rank in
            RankUpView(rank: rank) { withoutAnimation { newRank = nil } }
        }
        .confirms($parting, model)
        .task(id: Occasion(current: current, canPlay: canPlay)) { await play() }
        .onAppear {
            isOnScreen = true
            if let opening { withoutAnimation { sheet = opening } }
            openFriends()
        }
        .onDisappear { isOnScreen = false }
        .onChange(of: opensFriends) { openFriends() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in
                isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }

    static let space = "streaks"

    /// The flame moves only while it can be seen.
    private var isLive: Bool {
        isOnScreen && isUncovered && sheet == nil && newRank == nil && scenePhase == .active && !isLowPower
    }

    /// A widget's "Add a friend" opens the Friends sheet.
    private func openFriends() {
        guard opensFriends else { return }
        opensFriends = false
        sheet = .friends
    }

    private func withoutAnimation(_ change: () -> Void) {
        var instantly = Transaction()
        instantly.disablesAnimations = true
        withTransaction(instantly, change)
    }

    // MARK: Moments

    private struct Occasion: Equatable {
        let current: MyStreak
        let canPlay: Bool
    }

    private var canPlay: Bool {
        isOnScreen && isUncovered && !isBusy && sheet == nil && newRank == nil && scenePhase == .active
    }

    /// Brings the page up to date with my streak. Called off when something changes on
    /// the way, and then begun again from what is shown.
    private func play() async {
        guard canPlay else { return }
        let newRank = memory.rankToCelebrate(streak: current.streak, since: StreakMath.start(records: records, now: now))
        if newRank == nil { memory.rankWasSeen(current.rank, on: today) }
        let steps = StreakMoment.steps(from: shown, to: current, hasLitUp: memory.hasLitUp(on: today), newRank: newRank)
        for step in steps {
            switch step {
            case .lightUp(let next):
                // The page is seen as it was first, then the flame lights up.
                guard await pause(marks > 0 ? 0.15 : 0.7) else { return }
                memory.litUp(on: today)
                withAnimation(.easeInOut(duration: reduceMotion ? 0.6 : 1.5)) { shown = next }
                AccessibilityNotification.Announcement("\(StreakWords.number(next.streak)) day streak").post()
                guard await pause(reduceMotion ? 1 : 2.1) else { return }
            case .change(let next):
                withAnimation(.easeInOut(duration: 0.6)) { shown = next }
            case .newRank(let rank):
                guard await pause(0.5) else { return }
                memory.rankWasSeen(rank, on: today)
                // It fades in by itself. The rest follows when it has gone again.
                withoutAnimation { self.newRank = rank }
                return
            }
        }
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }

    // MARK: List

    private func list(_ layout: StreaksLayout) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ringButton(layout)
                VStack(spacing: layout.weekGap) {
                    StreakLine(mine: shown, type: layout.type)
                        .frame(height: layout.lineHeight)
                        .modifier(Vanishes(layout: layout, scroll: scroll, from: 0.01, to: 0.15))
                    StreakWeek(days: week, rank: shown.rank, type: layout.type)
                        .frame(maxWidth: 480)
                        .padding(.horizontal, 16.5)
                        .frame(height: layout.weekHeight, alignment: .top)
                        .modifier(Vanishes(layout: layout, scroll: scroll, from: 0.16, to: 0.42))
                }
                friends(layout)
                    .padding(.top, layout.listGap)
                    .padding(.horizontal, layout.margin)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height - layout.listGap } action: { listHeight = $0 }
                Color.clear.frame(height: layout.filler(listHeight: listHeight))
            }
            .frame(width: layout.size.width)
            .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .named(Self.space)).minY }
                action: { scroll.offset = $0 }
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(RingOrCard(layout: layout))
        .modifier(StartsSmall(isOn: startsSmall, travel: layout.travel))
        .refreshable { await model.load() }
        // Over the whole screen: the scroll view itself begins below the status bar.
        .mask(alignment: .top) {
            edges(layout).frame(width: layout.size.width, height: layout.size.height).offset(y: -layout.top)
        }
    }

    private var week: [StreakDay] {
        var records = records
        // Today as the flame shows it.
        if shown.today.isEmpty { records[today] = nil }
        return StreakDay.week(records: records, now: now)
    }

    /// The ring is drawn by the hero; this is where it can be tapped and what VoiceOver
    /// reads.
    private func ringButton(_ layout: StreaksLayout) -> some View {
        Color.clear
            .frame(height: layout.belowRing - layout.top)
            .overlay {
                Button { sheet = .ranks } label: { Color.clear.contentShape(Circle()) }
                    .buttonStyle(.plain)
                    .frame(width: layout.ringRadius * 2.2, height: layout.ringRadius * 2.2)
                    .tourAnchor(.flame)
                    .position(x: layout.ring.x, y: layout.ring.y - layout.top)
                    .accessibilityLabel(shown.spoken)
                    .accessibilityHint("Shows all ranks")
                    .modifier(Vanishes(layout: layout, scroll: scroll, from: 0.3, to: 0.5))
            }
    }

    /// Rows go out of sight below the small card, and grow faint above the tab bar.
    private func edges(_ layout: StreaksLayout) -> some View {
        VStack(spacing: 0) {
            if layout.pins {
                Color.clear.frame(height: layout.cardBottom + 1)
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 11)
            }
            Color.black
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.45), location: 0.56),
                                   .init(color: .black.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 84)
            Color.clear.frame(height: max(0, layout.bottom - 37))
        }
    }

    private var me: StreakEntry {
        StreakEntry(id: "you", name: "You", streak: shown.streak, completedToday: current.today, isYou: true,
                    avatar: myPhoto, privacy: myPrivacy, account: myAccount)
    }

    private var everyone: [PlacedEntry] { Leaderboard.placed([me] + model.friends) }

    @ViewBuilder
    private func friends(_ layout: StreaksLayout) -> some View {
        let everyone = everyone
        VStack(spacing: 0) {
            if let request = model.requests.first {
                RequestCard(request: request, others: model.requests.count - 1,
                            onAccept: { Task { await model.answer(request, accept: true) } },
                            onDecline: { Task { await model.answer(request, accept: false) } },
                            onSeeAll: { sheet = .friends })
                    .padding(.top, 1.5)
                    .padding(.bottom, 13)
                    .transition(.opacity)
            }
            if let note = model.note, model.state == .loaded {
                Label(note.text, systemImage: "wifi.slash")
                    .font(.system(size: 12.5 * layout.type, weight: .semibold))
                    .foregroundStyle(StreakTone.subtle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
                    .padding(.bottom, 9)
                    .transition(.opacity)
            }
            header(everyone.map(\.entry), type: layout.type)
            LazyVStack(spacing: 8.2) {
                ForEach(everyone) { placed in
                    row(placed)
                }
                rest
            }
            .padding(.top, 7.5)
        }
        .padding(.bottom, 14)
        .animation(Theme.motion, value: model.requests)
        .animation(Theme.motion, value: model.note)
        .animation(Theme.motion, value: everyone.map(\.id))
    }

    private func header(_ entries: [StreakEntry], type: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(PrayerCount.title(moment, entries: entries, isFriday: isFriday, today: today,
                                   isWaiting: !model.knowsToday))
                .fontWeight(.bold)
                .foregroundStyle(.white.opacity(0.95))
            Spacer(minLength: 0)
            if let time = PrayerCount.time(moment, now: now) {
                Text(time)
                    .fontWeight(.medium)
                    .foregroundStyle(StreakTone.subtle)
                    .accessibilityLabel(PrayerCount.time(moment, now: now, spoken: true) ?? time)
            }
        }
        .font(.system(size: 12.7 * type))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: 17.5 * type)
        .padding(.horizontal, 5)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func row(_ placed: PlacedEntry) -> some View {
        let row = StreakListRow(placed: placed, moment: moment, isFriday: isFriday,
                                shownRank: placed.entry.isYou ? shown.rank : nil, isWaiting: !model.knowsToday,
                                onOpen: { sheet = .person(placed.id) }, onMark: mark,
                                onNudge: { prayer in Task { await model.nudge(placed.id, for: prayer) } })
        if placed.entry.isYou {
            row
        } else {
            row.contextMenu { PartingButtons(friend: placed.entry) { parting = $0 } }
        }
    }

    /// What follows the rows: my code while there are few friends, or how loading goes.
    @ViewBuilder
    private var rest: some View {
        switch model.state {
        case .loading:
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("Loading your friends…")
            }
            .font(.system(size: 14.5 * type, weight: .medium))
            .foregroundStyle(StreakTone.subtle)
            .padding(.vertical, 22)
        case .failed:
            VStack(spacing: 12) {
                Text(model.note == .offline ? "No internet. Your friends will be back when you are."
                                            : "Can't load your friends right now.")
                    .multilineTextAlignment(.center)
                Button("Try Again") { Task { await model.load() } }
                    .buttonStyle(StreakButtonStyle(isGold: false))
            }
            .font(.system(size: 14.5 * type, weight: .medium))
            .foregroundStyle(StreakTone.subtle)
            .padding(.vertical, 20)
        case .loaded:
            if StreaksList.showsInvitation(friends: model.friends.count) {
                Text("Keeping a streak is sweeter together. Share your code and add your first friend.")
                    .font(.system(size: 14.5 * type, weight: .medium))
                    .foregroundStyle(StreakTone.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
            if StreaksList.showsCode(friends: model.friends.count) { FriendCodeCard(code: myCode) }
        }
    }

    private func mark(_ prayer: Prayer) {
        marks += 1
        onMark(prayer)
    }

    // MARK: Sheets

    @ViewBuilder
    private func content(of sheet: PageSheet) -> some View {
        // Sheets keep my rank's colours, also before the day's first prayer.
        let look = StreakLook.of(shown.rank)
        switch sheet {
        case .friends:
            FriendsSheet(model: model, code: myCode, look: look)
        case .ranks:
            RanksSheet(mine: current, look: look)
        case .person(let id):
            if let placed = everyone.first(where: { $0.id == id }) {
                FriendSheet(placed: placed, name: placed.entry.isYou ? myName : placed.entry.name,
                            myRecords: placed.entry.isYou ? records : nil, now: now, moment: moment,
                            isFriday: isFriday, look: look, model: model, onMark: mark)
            } else {
                // They are no friend any more.
                Color.clear.onAppear { self.sheet = nil }
            }
        }
    }
}

// MARK: - Pieces that move with the list

/// Comes to rest with the ring either large or small.
private struct RingOrCard: ScrollTargetBehavior {
    let layout: StreaksLayout

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = layout.rest(target.rect.minY)
    }
}

/// Scrolled up from the start, for the previews.
private struct StartsSmall: ViewModifier {
    let isOn: Bool
    let travel: CGFloat

    func body(content: Content) -> some View {
        #if DEBUG
        if isOn, #available(iOS 18, *) {
            content.modifier(Scrolled(travel: travel))
        } else {
            content
        }
        #else
        content
        #endif
    }

    #if DEBUG
    @available(iOS 18, *)
    private struct Scrolled: ViewModifier {
        let travel: CGFloat
        @State private var position = ScrollPosition()

        func body(content: Content) -> some View {
            content.scrollPosition($position).task {
                // Once the friends are there.
                try? await Task.sleep(for: .seconds(1.2))
                position.scrollTo(y: travel)
            }
        }
    }
    #endif
}

/// Fades with scrolling, and can't be tapped once it is gone.
private struct Vanishes: ViewModifier {
    let layout: StreaksLayout
    let scroll: StreaksScroll
    let from: CGFloat
    let to: CGFloat

    func body(content: Content) -> some View {
        let share = 1 - ramp(layout.progress(scroll.offset), from, to)
        content.opacity(share).allowsHitTesting(share > 0.5)
    }
}

private struct StreaksTopBar: View {
    let layout: StreaksLayout
    let scroll: StreaksScroll
    let requests: Int
    let onFriends: () -> Void

    var body: some View {
        HStack {
            Text("SalatStreaks")
                .font(Theme.exactFont(size: 31.7 * min(1.15, layout.type), .semibold))
                .foregroundStyle(.white)
                .fixedSize()
                .capCentered(31.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: onFriends) {
                PersonPlus()
                    .stroke(.white, style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                    .frame(width: 19, height: 19)
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.13), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1))
                    .contentShape(Circle().inset(by: -4))
            }
            .buttonStyle(PressableStyle())
            .tourAnchor(.addFriend)
            .overlay(alignment: .topTrailing) {
                if requests > 0 {
                    Text(requests > 99 ? "99+" : "\(requests)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 19, minHeight: 19)
                        .background(Color(hex: 0xF0424A), in: Capsule())
                        .offset(x: 3.5, y: -4)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(requests == 0 ? "Friends" : requests == 1 ? "Friends, 1 new request" : "Friends, \(requests) new requests")
            .accessibilityAddTraits(.isButton)
        }
        .padWindowButtons()
        .padding(.leading, layout.margin + 4)
        .padding(.trailing, layout.margin - 0.5)
        .frame(height: 42)
        .padding(.top, layout.titleY - 21)
        .offset(y: layout.pins ? 0 : -max(0, scroll.offset))
        .animation(Theme.motion, value: requests)
    }
}

/// Someone with a plus beside them, in thin lines.
private struct PersonPlus: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 24
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit) }
        var path = Path()
        path.addEllipse(in: CGRect(origin: at(4.7, 2.6), size: CGSize(width: 8.6 * unit, height: 8.6 * unit)))
        path.move(to: at(1.6, 21.4))
        path.addCurve(to: at(9, 14.6), control1: at(1.6, 17.2), control2: at(4.9, 14.6))
        path.addCurve(to: at(16.4, 21.4), control1: at(13.1, 14.6), control2: at(16.4, 17.2))
        path.move(to: at(19.4, 6.4))
        path.addLine(to: at(19.4, 13))
        path.move(to: at(16.1, 9.7))
        path.addLine(to: at(22.7, 9.7))
        return path
    }
}

/// The small card opens the ranks, like the ring it was.
private struct SmallCardButton: View {
    let layout: StreaksLayout
    let scroll: StreaksScroll
    let label: String
    let action: () -> Void

    var body: some View {
        if layout.progress(scroll.offset) > 0.9 {
            Button(action: action) { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .frame(width: layout.cardWidth, height: layout.cardHeight)
                .position(x: layout.size.width / 2, y: layout.cardTop + layout.cardHeight / 2)
                .ignoresSafeArea()
                .accessibilityLabel(label)
                .accessibilityHint("Shows all ranks")
        }
    }
}

// MARK: - For the widgets

/// My friends and me with small photos, for the SalatStreaks widget.
enum LeaderboardSnapshot {
    static func publish(me: StreakEntry, friends: [StreakEntry]) {
        let day = DayKey.string(for: Date())
        SharedStore.saveLeaderboard(([me] + friends).map { entry in
            let photo = SharedStore.cacheAvatar(thumbnailJPEG(entry.avatar), for: entry.id)
            return Self.entry(entry, photo: photo, day: day)
        })
        WidgetReloader.reload()
    }

    /// The widget shows a friend's prayers only where this app does.
    static func entry(_ entry: StreakEntry, photo: String?, day: String) -> LeaderEntry {
        LeaderEntry(id: entry.id, name: entry.name, streak: entry.streak,
                    completedCount: entry.completedToday.count, isYou: entry.isYou, avatarFile: photo,
                    prayed: entry.isStreakOnly ? nil : entry.completedToday, day: day, theirDay: entry.today,
                    account: entry.account, keepsPrayers: entry.isYou && entry.privacy == .streakOnly ? true : nil)
    }

    /// Downscale a profile photo to a small thumbnail so the widget stays well
    /// under its memory limit. Returns nil for a missing photo (widget falls
    /// back to the first letter).
    static func thumbnailJPEG(_ data: Data?, side: CGFloat = 96) -> Data? {
        guard let data, let image = UIImage(data: data) else { return nil }
        // The shorter side fills the circle.
        let scale = min(1, side / max(1, min(image.size.width, image.size.height)))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
