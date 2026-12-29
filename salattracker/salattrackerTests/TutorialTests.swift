//
//  TutorialTests.swift
//  salattrackerTests
//
//  Who sees the tutorial, that going through it changes nothing by itself, and that its
//  tips are readable and in the right place on every iPhone.
//

import SwiftUI
import XCTest
@testable import salattracker

@MainActor
final class TutorialTests: XCTestCase {
    private var restore: () -> Void = {}
    private let key = "hasCompletedOnboarding"
    private let user = "test-tutorial"

    /// Signed in, on a phone where the tutorial wasn't seen yet. Put back afterwards.
    override func setUp() async throws {
        let token = SharedKeychain.token
        let group = AppGroup.defaults, saved = [SharedKeys.displayName, "authUsername", SharedKeys.leaderboard]
            .map { ($0, group.object(forKey: $0)) }
        let own = [PendingAuth.key, key, PrivacyPolicy.acceptedKey].map { ($0, UserDefaults.standard.object(forKey: $0)) }
        restore = { [user] in
            SharedKeychain.token = token
            for (key, value) in saved { group.set(value, forKey: key) }
            for (key, value) in own { UserDefaults.standard.set(value, forKey: key) }
            for key in [SharedKeys.records(for: user), SharedKeys.unsyncedDays(for: user), SharedKeys.keepBothOnSync(for: user)] {
                group.removeObject(forKey: key)
            }
        }
        UserDefaults.standard.set(0, forKey: PrivacyPolicy.acceptedKey)
        UserDefaults.standard.set(false, forKey: key)
        SharedKeychain.token = "t7"
        AppGroup.defaults.set(user, forKey: "authUsername")
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(StubServer.self)
        restore()
        TestAccounts.forget(user)
    }

    /// Someone logged in, whose friends see `privacy` (nil: never chosen).
    private func account(_ privacy: String?, records: String = "", store: PrayerStore? = nil) async -> AuthManager {
        let choice = privacy.map { #","friendPrivacy":"\#($0)""# } ?? ""
        let offset = TimeZone.current.secondsFromGMT() / 60
        StubServer.start([
            "GET /me": (200, #"{"username":"\#(user)","friendCode":"777777","email":"a@b.co","emailVerified":true,"displayName":"Noor","tzOffset":\#(offset)\#(choice)}"#),
            "GET /records": (200, #"{"records":{\#(records)}}"#), "GET /friends": (200, #"{"friends":[]}"#),
            "PUT /privacy": (200, "{}"),
        ])
        let auth = AuthManager(store: store ?? PrayerStore())
        for _ in 0..<200 where !auth.profileLoaded { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(auth.profileLoaded)
        return auth
    }

    /// Everything this account asked the server to change.
    private var changes: [String] { StubServer.asked.filter { !$0.hasPrefix("GET ") } }

    // MARK: Who sees it

    /// The key is on people's phones since the first tutorial.
    func testPeopleWhoAlreadyUseTheAppDoNotSeeIt() {
        XCTAssertEqual(OnboardingCoordinator.completedKey, key)
        UserDefaults.standard.set(true, forKey: key)
        let onboarding = OnboardingCoordinator()
        onboarding.startIfNew(isSignedIn: true, needsAccountSetup: false)
        XCTAssertEqual(onboarding.phase, .inactive)
        XCTAssertFalse(onboarding.isActive)
    }

    func testSomeoneNewSeesItOnce() {
        let onboarding = OnboardingCoordinator()
        onboarding.startIfNew(isSignedIn: false, needsAccountSetup: false)
        XCTAssertFalse(onboarding.isActive, "after logging in")
        onboarding.startIfNew(isSignedIn: true, needsAccountSetup: true)
        XCTAssertFalse(onboarding.isActive, "after the name step")
        onboarding.startIfNew(isSignedIn: true, needsAccountSetup: false)
        XCTAssertEqual(onboarding.phase, .location)

        // The same call comes again and again while the app loads.
        onboarding.next()
        onboarding.startIfNew(isSignedIn: true, needsAccountSetup: false)
        XCTAssertEqual(onboarding.phase, .notifications)

        XCTAssertFalse(OnboardingCoordinator.hasCompleted, "not before its end")
        onboarding.complete()
        XCTAssertTrue(OnboardingCoordinator.hasCompleted)
        onboarding.startIfNew(isSignedIn: true, needsAccountSetup: false)
        XCTAssertFalse(onboarding.isActive)
    }

    // MARK: From page to page

    func testTheOrderOfThePages() {
        let onboarding = OnboardingCoordinator()
        onboarding.start()
        XCTAssertEqual(onboarding.phase, .location)
        onboarding.next()
        XCTAssertEqual(onboarding.phase, .notifications)
        onboarding.next()
        XCTAssertEqual(onboarding.phase, .friends)
        onboarding.next()
        var tabs: [AppTab?] = []
        for tip in Tip.allCases {
            XCTAssertEqual(onboarding.phase, .tips)
            XCTAssertEqual(onboarding.tip, tip)
            tabs.append(onboarding.tab)
            onboarding.nextTip()
        }
        XCTAssertEqual(tabs, [.tracker, .tracker, .qibla, .streaks])
        XCTAssertEqual(onboarding.phase, .ready)
        XCTAssertEqual(onboarding.tab, .tracker, "Go to my prayers")
        onboarding.complete()
        XCTAssertEqual(onboarding.phase, .inactive)
    }

    func testBack() {
        let onboarding = onTip(.streaks)
        onboarding.previousTip()
        XCTAssertEqual(onboarding.tip, .qibla)
        onboarding.previousTip()
        onboarding.previousTip()
        XCTAssertEqual(onboarding.tip, .mark)
        onboarding.previousTip()
        XCTAssertEqual(onboarding.tip, .mark)
        XCTAssertEqual(onboarding.phase, .tips)
    }

    func testSkipWorksOnEveryTip() {
        for tip in Tip.allCases {
            UserDefaults.standard.set(false, forKey: key)
            let onboarding = onTip(tip)
            onboarding.offer(Practice(prayer: .asr, isExample: false))
            onboarding.skipTips()
            XCTAssertEqual(onboarding.phase, .ready, "\(tip)")
            XCTAssertNil(onboarding.practice)
            onboarding.complete()
            onboarding.startIfNew(isSignedIn: true, needsAccountSetup: false)
            XCTAssertFalse(onboarding.isActive, "skipped is seen")
        }
    }

    /// A page that draws itself the moment it hears of a change has to see the new step.
    func testStepsAreAnnouncedOnceTheyHaveChanged() {
        let onboarding = OnboardingCoordinator()
        var heard: [OnboardingCoordinator.Phase] = []
        let listening = onboarding.objectWillChange.sink { heard.append(onboarding.phase) }
        onboarding.start()
        onboarding.next()
        XCTAssertEqual(heard.last, .notifications)
        XCTAssertFalse(heard.dropFirst(3).contains(.inactive))
        listening.cancel()
    }

    private func onTip(_ tip: Tip) -> OnboardingCoordinator {
        let onboarding = OnboardingCoordinator()
        onboarding.start()
        for _ in 0..<(3 + tip.rawValue) { if onboarding.isOnTips { onboarding.nextTip() } else { onboarding.next() } }
        XCTAssertEqual(onboarding.tip, tip)
        return onboarding
    }

    // MARK: It changes nothing by itself

    /// The whole tutorial on the real app, with the practice circle tapped.
    func testReplayAndPracticeChangeNothing() async throws {
        let days = [Date(), Date().addingTimeInterval(-86_400)].map { DayKey.string(for: $0) }
        let store = PrayerStore()
        let auth = await account("streak_only", records: days.map { #""\#($0)":{"fard":["fajr"],"sunnah":[],"witr":false}"# }
            .joined(separator: ","), store: store)
        for _ in 0..<100 where store.records.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        let kept = store.records
        XCTAssertEqual(kept.count, 2)
        let streak = store.streak
        let settings = ["selectedCityData", SharedKeys.calcMethod, SharedKeys.asrMadhab, SharedKeys.streakReminder]
        func saved() -> [String] { settings.map { "\($0) \(AppGroup.defaults.object(forKey: $0) ?? "-")" }
            + ["\(UserDefaults.standard.object(forKey: "soundEffects") ?? "-")"] }
        let before = saved()

        let onboarding = OnboardingCoordinator()
        let app = ContentView()
            .environmentObject(store).environmentObject(auth).environmentObject(onboarding)
            .environmentObject(AppUpdateManager()).environmentObject(AnnouncementManager())
            .environmentObject(DeepLinkRouter())
        let window = try show(app, .large)
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(300))
        StubServer.asked = []
        onboarding.start()
        for _ in 0..<3 {
            try await Task.sleep(for: .milliseconds(300))
            onboarding.next()
        }
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(onboarding.practice?.isMarked, false, "the first tip has its circle")
        onboarding.tapPractice()
        XCTAssertEqual(onboarding.practice?.isMarked, true)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(store.records, kept)
        XCTAssertEqual(store.streak, streak)
        onboarding.nextTip()
        XCTAssertNil(onboarding.practice, "as it really was")
        try await Task.sleep(for: .milliseconds(400))
        onboarding.nextTip()
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertNotNil(onboarding.cardTop, "the globe knows where the card begins")
        onboarding.nextTip()
        try await Task.sleep(for: .milliseconds(400))
        onboarding.nextTip()
        XCTAssertEqual(onboarding.phase, .ready)
        try await Task.sleep(for: .milliseconds(400))
        onboarding.complete()
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertEqual(store.records, kept)
        XCTAssertEqual(store.streak, streak)
        XCTAssertEqual(SharedStore.records(for: user), kept, "for the widgets, too")
        XCTAssertEqual(SharedStore.unsyncedDays(for: user), [])
        XCTAssertEqual(changes, [], "nothing for the server or friends")
        XCTAssertEqual(auth.friendPrivacy, "streak_only")
        XCTAssertEqual(saved(), before)
    }

    func testWhatContinueSavesOnWhatFriendsSee() async {
        for saved in FriendPrivacy.allCases {
            let auth = await account(saved.rawValue)
            XCTAssertEqual(auth.shownPrivacy, saved)
            XCTAssertNil(auth.privacyToSave(nil), "already saved")
            for picked in FriendPrivacy.allCases {
                XCTAssertEqual(auth.privacyToSave(picked), picked == saved ? nil : picked)
            }
        }
        // Someone new: "Full" is shown as chosen, and saved by "Continue".
        let auth = await account(nil)
        XCTAssertEqual(auth.shownPrivacy, .full)
        XCTAssertEqual(auth.privacyToSave(nil), .full)
        XCTAssertEqual(auth.privacyToSave(.streakOnly), .streakOnly)
        XCTAssertEqual(changes, [])
    }

    /// Right after signing up, the app hasn't asked for the profile yet.
    func testSomeoneNewFindsFullChosen() async throws {
        _ = await account(nil)
        SharedKeychain.token = nil
        let auth = AuthManager(store: PrayerStore())
        StubServer.answers["POST /display-name"] = (200, #"{"displayName":"Noor"}"#)
        try await auth.completeSignup(token: "t7", username: user, friendCode: nil, email: "a@b.co",
                                      usesApple: false, displayName: "Noor", photo: nil)
        XCTAssertNil(auth.shownPrivacy)
        let onboarding = OnboardingCoordinator()
        onboarding.start()
        let window = try show(TutorialPages(onboarding: onboarding, auth: auth, locationManager: LocationManager(),
                                            store: PrayerStore(sampleRecords: [:])), .large)
        defer { window.isHidden = true }
        for _ in 0..<100 where auth.offeredPrivacy == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(auth.offeredPrivacy, .full)
        XCTAssertNil(auth.friendPrivacy, "saved only by Continue")
        XCTAssertEqual(auth.privacyToSave(nil), .full)
        for _ in 0..<100 where auth.shownPrivacy != .streakOnly { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(auth.shownPrivacy, .streakOnly, "what friends see until then")
        await auth.setFriendPrivacy(.full)
        XCTAssertNil(auth.privacyToSave(nil))
        XCTAssertEqual(auth.shownPrivacy, .full)
    }

    func testWithoutTheServerNothingIsChosenForAnyone() {
        SharedKeychain.token = nil
        StubServer.start([:])
        let auth = AuthManager(store: PrayerStore())
        XCTAssertNil(auth.shownPrivacy)
        XCTAssertNil(auth.privacyToSave(nil))
        XCTAssertEqual(auth.privacyToSave(.streakOnly), .streakOnly)
    }

    // MARK: The practice circle

    func testWhichPrayerToPracticeWith() {
        let day = Calendar.current.startOfDay(for: Date())
        func at(_ hour: Double) -> Date { day.addingTimeInterval(hour * 3600) }
        let times: [Prayer: Date] = [.fajr: at(5), .dhuhr: at(12), .asr: at(15), .maghrib: at(17), .isha: at(19)]
        func pick(_ hour: Double, _ marked: Set<Prayer>) -> Practice { .now(at(hour), times: times, marked: marked) }

        // The newest that can be marked now.
        XCTAssertEqual(pick(16, []), Practice(prayer: .asr, isExample: false))
        XCTAssertEqual(pick(16, [.asr]), Practice(prayer: .dhuhr, isExample: false))
        XCTAssertEqual(pick(23, [.fajr]), Practice(prayer: .isha, isExample: false))
        // None has come yet, or all that have come are marked.
        XCTAssertEqual(pick(2, []), Practice(prayer: .fajr, isExample: true))
        XCTAssertEqual(pick(16, [.fajr, .dhuhr, .asr]), Practice(prayer: .maghrib, isExample: true))
        XCTAssertEqual(pick(23, Set(Prayer.allCases)), Practice(prayer: .isha, isExample: true))
        // Before the times are known.
        XCTAssertEqual(Practice.now(at(16), times: [:], marked: []), Practice(prayer: .fajr, isExample: true))
    }

    func testThePracticeIsOnlyInTheFirstTip() {
        let onboarding = onTip(.history)
        onboarding.offer(Practice(prayer: .asr, isExample: false))
        XCTAssertNil(onboarding.practice)
        onboarding.previousTip()
        onboarding.offer(Practice(prayer: .asr, isExample: false))
        onboarding.tapPractice()
        // A prayer that comes in the meantime doesn't move it.
        onboarding.offer(Practice(prayer: .maghrib, isExample: false))
        XCTAssertEqual(onboarding.practice, Practice(prayer: .asr, isExample: false, isMarked: true))
        onboarding.tapPractice()
        XCTAssertEqual(onboarding.practice?.isMarked, false)
        onboarding.nextTip()
        onboarding.previousTip()
        XCTAssertNil(onboarding.practice, "starts anew")
    }

    // MARK: The words

    func testTheExampleNotificationsAreTheRealOnes() {
        let shown = ExampleNotification.all
        XCTAssertEqual(shown.map(\.title), ["Maghrib", "SmartSalat", "Your 43 day streak ends tonight 🔥"])
        XCTAssertEqual(shown[0].body, "Maghrib has arrived! Complete it and Allah will reward you!")
        XCTAssertEqual(shown[0].body, NotificationScheduler.words(for: "Maghrib").body)
        XCTAssertEqual(shown[2].body, StreakReminder(day: "", time: Date(), streak: 43).body)
        // `nudge` in app.py: title "SmartSalat", body f"{name} nudged you to pray {prayer}."
        XCTAssertEqual(shown[1].body, "Yusuf nudged you to pray Asr.")
    }

    func testTheWordsOfTheTips() {
        XCTAssertEqual(Tip.allCases.map(\.title), ["Prayed? Tap this circle", "Forgot to mark one?", "Find the Qibla", "Grow your flame"])
        XCTAssertEqual(Tip.allCases.map(\.message), [
            "It turns green and counts for today. Pray at least one a day to keep your streak.",
            "Open History, pick the day and fix it.",
            "Turn your \(Pad.isPad ? "iPad" : "phone") until the line points to the Kaaba and the globe glows.",
            "Your rank goes up as your streak grows. Tap the top button to add friends.",
        ])
    }

    /// The example ends as the tip says: facing the Kaaba, where the globe glows.
    func testTheExampleGlobeTurnsToTheQibla() async throws {
        let heading = ExampleHeading()
        var last: Double?
        heading.onReading = { last = $0.heading }
        heading.start()
        for _ in 0..<120 {
            try await Task.sleep(for: .milliseconds(50))
            if let last, abs(last - ExampleHeading.path.direction) < 0.01 { break }
        }
        heading.stop()
        XCTAssertEqual(try XCTUnwrap(last), ExampleHeading.path.direction, accuracy: 0.01)
    }

    // MARK: Small and big iPhones

    private struct Phone {
        let name: String, size: CGSize, insets: EdgeInsets
        init(_ name: String, _ width: CGFloat, _ height: CGFloat, top: CGFloat, bottom: CGFloat, side: CGFloat = 0) {
            (self.name, size) = (name, CGSize(width: width, height: height))
            insets = EdgeInsets(top: top, leading: side, bottom: bottom, trailing: side)
        }
        static let all = [
            Phone("SE", 375, 667, top: 20, bottom: 0), Phone("mini", 375, 812, top: 50, bottom: 34),
            Phone("16", 393, 852, top: 59, bottom: 34), Phone("Pro Max", 440, 956, top: 62, bottom: 34),
            Phone("16 on its side", 852, 393, top: 0, bottom: 21, side: 59), Phone("iPad", 1024, 1366, top: 24, bottom: 20),
        ]
    }

    /// Wherever the prayer, the button or the ring is, and however long the words are.
    func testTheCardIsOnTheScreenAndOffWhatItIsAbout() {
        for phone in Phone.all {
            let screen = CGRect(origin: .zero, size: phone.size)
            let free = CGRect(x: phone.insets.leading, y: phone.insets.top,
                              width: screen.width - phone.insets.leading - phone.insets.trailing,
                              height: screen.height - phone.insets.top - phone.insets.bottom)
            for tip in Tip.allCases {
                for natural in stride(from: CGFloat(140), through: 900, by: 95) {
                    for y in stride(from: free.minY, through: free.maxY - 60, by: 20) {
                        let spots = self.spots(tip, screen: phone.size, y: y, cardTop: nil)
                        let place = TipPlace(tip: tip, spots: spots, screen: phone.size, insets: phone.insets, natural: natural)
                        let name = "\(phone.name), \(tip), \(natural) high, spot at \(y)"
                        XCTAssertTrue(free.insetBy(dx: 0, dy: -0.5).contains(place.frame), "\(name): \(place.frame)")
                        XCTAssertLessThanOrEqual(place.frame.height, natural, name)
                        XCTAssertGreaterThanOrEqual(place.frame.height, min(natural, TipPlace.least), name)
                        XCTAssertTrue((place.frame.minX + 29...place.frame.maxX - 29).contains(place.arrowX), name)
                        guard tip != .qibla, let arrow = place.arrow else { continue }
                        XCTAssertFalse(place.frame.intersects(spots.target!), name)
                        XCTAssertEqual(arrow == .top ? place.frame.minY - spots.target!.maxY : spots.target!.minY - place.frame.maxY,
                                       TipPlace.gap, accuracy: 0.01, name)
                    }
                }
            }
        }
    }

    /// As in the picture: the first card above its prayer, the others below their spot.
    func testTheCardIsWhereThePictureHasIt() {
        let phone = Phone.all[2]
        func place(_ tip: Tip, _ y: CGFloat) -> (VerticalEdge?, CGRect) {
            let place = TipPlace(tip: tip, spots: spots(tip, screen: phone.size, y: y, cardTop: nil), screen: phone.size,
                                 insets: phone.insets, natural: 165)
            return (place.arrow, place.frame)
        }
        XCTAssertEqual(place(.mark, 570).0, .bottom)
        XCTAssertEqual(place(.history, 440).0, .top)
        XCTAssertEqual(place(.streaks, 115).0, .top)
        let globe = place(.qibla, 100)
        XCTAssertEqual(globe.0, .top)
        XCTAssertEqual(globe.1.maxY, 852 - 34, accuracy: 0.01)
        XCTAssertEqual(globe.1.minX, 16, accuracy: 0.01)
        XCTAssertEqual(globe.1.width, 361, accuracy: 0.01)
    }

    /// However long the words are, you and the Kaaba both fit on the globe above them.
    func testTheGlobeStaysLargeEnough() {
        for phone in Phone.all where phone.size.height > phone.size.width {
            let words = phone.insets.top + 60
            let place = TipPlace(tip: .qibla, spots: spots(.qibla, screen: phone.size, y: words, cardTop: nil),
                                 screen: phone.size, insets: phone.insets, natural: 900)
            let free = place.frame.minY - GlobeSpot.border - (words + 79)
            XCTAssertGreaterThanOrEqual(free, GlobeSpot.leastHeight - 0.01, phone.name)
            let globe = GlobeSpot(in: CGSize(width: phone.size.width, height: free), hint: false)
            XCTAssertGreaterThan(globe.radius * 2, GlobePose.leastGap + 30, phone.name)
            let pose = GlobePose(path: ExampleHeading.path, left: 0, radius: globe.radius)
            XCTAssertEqual(pose.hidden, 0, "\(phone.name): the Kaaba is on it")
        }
    }

    /// A phone on its side has the globe beside its words, so the card is beside it, too.
    func testOnItsSideTheCardIsBesideTheGlobe() {
        let phone = Phone.all[4]
        let globe = CGRect(x: 440, y: 10, width: 353, height: 352)
        let spots = TipSpots(.qibla, screen: phone.size, cardTop: 200) {
            [.qiblaWords: CGRect(x: 79, y: 60, width: 361, height: 79), .qiblaGlobe: globe][$0]
        }
        XCTAssertTrue(globe.contains(spots.lit[0].rect))
        for natural in [CGFloat(170), 900] {
            let place = TipPlace(tip: .qibla, spots: spots, screen: phone.size, insets: phone.insets, natural: natural)
            XCTAssertLessThan(place.frame.maxX, spots.target!.minX)
            XCTAssertGreaterThanOrEqual(place.frame.minX, phone.insets.leading)
            XCTAssertGreaterThanOrEqual(place.frame.minY, 0)
            XCTAssertLessThanOrEqual(place.frame.maxY, 393 - 21)
            XCTAssertNil(place.arrow)
        }
    }

    /// The finger's ring is around the circle on the right, inside the gold frame's row.
    func testTheRingIsAroundTheCircle() throws {
        let row = CGRect(x: 18, y: 500, width: 357, height: 50), circle = CGRect(x: 331, y: 510, width: 30, height: 30)
        let spots = TipSpots(.mark, screen: CGSize(width: 393, height: 852), cardTop: nil) { [.row: row, .circle: circle][$0] }
        let ring = try XCTUnwrap(spots.ring)
        XCTAssertEqual(ring.midX, circle.midX)
        XCTAssertEqual(ring.midY, circle.midY)
        XCTAssertGreaterThanOrEqual(ring.width, 44, "large enough to tap")
        XCTAssertEqual(spots.pointAt, circle.midX)
        XCTAssertTrue(spots.lit[0].rect.contains(row))
        // Nothing is lit until the page is there.
        XCTAssertNil(TipSpots(.mark, screen: .zero, cardTop: nil) { _ in nil }.target)
    }

    private func spots(_ tip: Tip, screen: CGSize, y: CGFloat, cardTop: CGFloat?) -> TipSpots {
        TipSpots(tip, screen: screen, cardTop: cardTop) { id in
            switch id {
            case .row: CGRect(x: 18, y: y, width: screen.width - 36, height: 50)
            case .circle: CGRect(x: screen.width - 62, y: y + 10, width: 30, height: 30)
            case .history: CGRect(x: screen.width - 110, y: y, width: 92, height: 32)
            case .qiblaWords: CGRect(x: 0, y: y, width: screen.width, height: 79)
            case .flame: CGRect(x: screen.width / 2 - 125, y: y, width: 250, height: 250)
            case .addFriend: CGRect(x: screen.width - 60, y: 60, width: 42, height: 42)
            case .qiblaGlobe, .qiblaExample, .invitation: nil
            }
        }
    }

    // MARK: Text sizes

    /// On the smallest iPhone: whole without scrolling with normal text, and scrolling
    /// with the largest, above a button that is always on the screen.
    func testThePagesScrollOnlyWithLargeText() async throws {
        let auth = await account("full")
        let store = PrayerStore(sampleRecords: [:])
        let onboarding = OnboardingCoordinator()
        onboarding.start()
        for step in 1...4 {
            let pages = TutorialPages(onboarding: onboarding, auth: auth, locationManager: LocationManager(), store: store)
            for (textSize, scrolls) in [(DynamicTypeSize.large, false), (.accessibility5, true)] {
                let window = try show(pages, textSize)
                defer { window.isHidden = true }
                let scroll = try XCTUnwrap(scrollView(in: window))
                XCTAssertEqual(scroll.contentSize.height > scroll.bounds.height + 1, scrolls,
                               "page \(step), \(textSize): \(scroll.contentSize) in \(scroll.bounds.size)")
                XCTAssertLessThanOrEqual(scroll.contentSize.width, scroll.bounds.width + 1)
                XCTAssertLessThanOrEqual(scroll.convert(scroll.bounds, to: nil).maxY, window.bounds.height - 56 - 40,
                                         "page \(step), \(textSize): room for the button")
            }
            if step < 3 { onboarding.next() } else if step == 3 { onboarding.skipTips() }
        }
        XCTAssertEqual(changes, [], "looking at them saves nothing")
    }

    /// The card's words scroll when they are too long, and its buttons stay below them.
    func testTheTipsScrollOnlyWithLargeText() async throws {
        for tip in Tip.allCases {
            let onboarding = onTip(tip)
            let overlay = GeometryReader { TipOverlay(onboarding: onboarding, anchors: [:], proxy: $0) }
            for textSize in [DynamicTypeSize.large, .accessibility5] {
                let window = try show(overlay, textSize)
                defer { window.isHidden = true }
                // Without the app's page behind it, the card comes after a second.
                try await Task.sleep(for: .milliseconds(1500))
                window.layoutIfNeeded()
                guard let scroll = scrollView(in: window) else { continue }
                XCTAssertGreaterThan(textSize, .large, "\(tip): whole with normal text")
                XCTAssertLessThanOrEqual(scroll.contentSize.width, scroll.bounds.width + 1)
                XCTAssertLessThan(scroll.convert(scroll.bounds, to: nil).maxY, window.bounds.height - 12 - 15 - 44, "\(tip)")
            }
        }
    }

    private func show(_ view: some View, _ textSize: DynamicTypeSize) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
        window.rootViewController = UIHostingController(rootView: view.dynamicTypeSize(textSize))
        window.isHidden = false
        window.layoutIfNeeded()
        RunLoop.current.run(until: Date() + 0.3)
        return window
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { self.scrollView(in: $0) }.first
    }
}
