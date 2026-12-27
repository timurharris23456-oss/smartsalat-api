//
//  SettingsTests.swift
//  salattrackerTests
//
//  What Settings saves and how it says it. The saved values are on people's phones
//  already, so they may never change.
//

import Adhan
import CoreLocation
import SwiftUI
import XCTest
@testable import salattracker

@MainActor
final class SettingsTests: XCTestCase {
    private var before: [String: Any?] = [:]
    private let keys = ["calcMethod", "asrMadhab"]

    override func setUp() async throws {
        for key in keys { before[key] = AppGroup.defaults.object(forKey: key) }
    }

    override func tearDown() async throws {
        for key in keys { AppGroup.defaults.set(before[key] ?? nil, forKey: key) }
    }

    // MARK: Saved values

    func testTheKeysAreTheOnesOnPeoplesPhones() {
        XCTAssertEqual(SharedKeys.calcMethod, "calcMethod")
        XCTAssertEqual(SharedKeys.asrMadhab, "asrMadhab")
        XCTAssertEqual(SharedKeys.streakReminder, "streakReminder")
    }

    func testEveryMethodIsStillThereWithItsSavedValue() {
        XCTAssertEqual(CalcMethod.allCases.map(\.rawValue),
                       ["northAmerica", "muslimWorldLeague", "egyptian", "karachi", "ummAlQura", "dubai",
                        "kuwait", "qatar", "singapore", "turkey", "tehran"])
        XCTAssertEqual(CalcMethod.allCases.map(\.label),
                       ["ISNA (North America)", "Muslim World League", "Egyptian General Authority",
                        "Univ. of Islamic Sciences, Karachi", "Umm al-Qura (Makkah)", "Dubai", "Kuwait", "Qatar",
                        "Singapore", "Diyanet (Turkey)", "Tehran"])
        XCTAssertEqual(AsrTime.allCases.map(\.rawValue), ["standard", "hanafi"])
    }

    /// Anything else that was saved is calculated with ISNA, so that is what is shown.
    func testUnknownSavedValues() {
        XCTAssertEqual(CalcMethod.saved("something"), .northAmerica)
        XCTAssertEqual(CalcMethod.saved("tehran"), .tehran)
        XCTAssertEqual(AsrTime.saved("something"), .standard)
        XCTAssertEqual(AsrTime.saved("hanafi"), .hanafi)
    }

    /// The name with the gold check has to be the method the times come from.
    func testTheMethodShownIsTheOneCalculatedWith() {
        let expected: [CalcMethod: CalculationMethod] = [
            .northAmerica: .northAmerica, .muslimWorldLeague: .muslimWorldLeague, .egyptian: .egyptian,
            .karachi: .karachi, .ummAlQura: .ummAlQura, .dubai: .dubai, .kuwait: .kuwait, .qatar: .qatar,
            .singapore: .singapore, .turkey: .turkey, .tehran: .tehran
        ]
        for method in CalcMethod.allCases {
            AppGroup.defaults.set(method.rawValue, forKey: SharedKeys.calcMethod)
            XCTAssertEqual(PrayerTimeService().calculationParams().method, expected[method], method.label)
        }
        AppGroup.defaults.removeObject(forKey: SharedKeys.calcMethod)
        XCTAssertEqual(PrayerTimeService().calculationParams().method, .northAmerica)
        XCTAssertEqual(CalcMethod.standard, .northAmerica)
    }

    func testHanafiAsrIsLater() throws {
        let springfield = CLLocationCoordinate2D(latitude: 38.7893, longitude: -77.1872)
        func asr(_ time: AsrTime) throws -> Date {
            AppGroup.defaults.set(time.rawValue, forKey: SharedKeys.asrMadhab)
            return try XCTUnwrap(PrayerTimeService().prayers(on: Date(timeIntervalSince1970: 1_798_300_000),
                                                             at: springfield)).asr
        }
        XCTAssertGreaterThan(try asr(.hanafi), try asr(.standard))
    }

    // MARK: Words

    func testShortNames() {
        XCTAssertEqual(CalcMethod.allCases.map(\.shortName),
                       ["ISNA", "Muslim World League", "Egyptian", "Karachi", "Umm al-Qura", "Dubai", "Kuwait",
                        "Qatar", "Singapore", "Diyanet", "Tehran"])
        XCTAssertEqual(AsrTime.allCases.map(\.shortName), ["Standard", "Hanafi"])
        XCTAssertEqual(AsrTime.allCases.map(\.label), ["Standard (Shafi'i, Maliki, Hanbali)", "Hanafi (later)"])
    }

    /// Friends always get the name and the photo. Only with Full they also get the prayers
    /// of today and the calendar, and can nudge.
    func testWhatFriendsSeeIsWhatTheServerGivesThem() {
        for word in ["streak", "prayers", "calendar", "nudge you"] {
            XCTAssertTrue(FriendPrivacy.full.detail.contains(word), word)
        }
        let streakOnly = FriendPrivacy.streakOnly.detail
        XCTAssertTrue(streakOnly.hasPrefix("Only your name, photo and streak."))
        XCTAssertTrue(streakOnly.hasSuffix("No prayers, calendar or nudges."))
        // The tutorial says the same as Settings.
        for word in ["streak", "prayers", "calendar", "nudge you"] {
            XCTAssertTrue(FriendPrivacy.full.caption.contains(word), word)
        }
        XCTAssertEqual(FriendPrivacy.streakOnly.caption,
                       "Friends see only your name, photo and streak. No prayers, calendar or nudges.")
        XCTAssertEqual(FriendPrivacy.title, "What friends see")
        XCTAssertEqual(FriendPrivacy.allCases.map(\.label), ["Full", "Streak only"])
        XCTAssertEqual(FriendPrivacy.allCases.map(\.rawValue), ["full", "streak_only"])
    }

    func testCityNames() {
        func parts(_ name: String, _ country: String) -> [String] {
            let parts = City(name: name, country: country, latitude: 0, longitude: 0, timeZoneID: "UTC").parts
            return [parts.name, parts.region]
        }
        XCTAssertEqual(parts("Springfield, VA", "United States"), ["Springfield", "VA, United States"])
        XCTAssertEqual(parts("Makkah", "Saudi Arabia"), ["Makkah", "Saudi Arabia"])
        XCTAssertEqual(parts("Singapore", ""), ["Singapore", ""])
        XCTAssertEqual(parts("Springfield, VA", ""), ["Springfield", "VA"])
    }

    // MARK: The tutorial

    /// Looking at the page saves nothing: only picking a card and "Continue" does.
    func testOpeningWhatFriendsSeeChoosesNothing() throws {
        var saved: [FriendPrivacy] = []
        let window = try show(FriendPrivacyChoiceView { saved.append($0) }, .large)
        window.isHidden = true
        XCTAssertEqual(saved, [])
    }

    /// On the smallest iPhone: still with normal text, and scrolling with the largest.
    func testLocationAndNotificationsScrollWithLargeText() throws {
        let store = PrayerStore(sampleRecords: [:])
        for step in [0, 1] {
            let onboarding = OnboardingCoordinator()
            onboarding.phase = .permissions
            onboarding.permissionStep = step
            let pages = OnboardingPages(onboarding: onboarding, auth: AuthManager(store: store),
                                        locationManager: LocationManager(), store: store,
                                        selectedTab: .constant(.tracker))
            for (textSize, scrolls) in [(DynamicTypeSize.large, false), (.accessibility5, true)] {
                let window = try show(pages, textSize)
                defer { window.isHidden = true }
                let scroll = try XCTUnwrap(scrollView(in: window))
                XCTAssertEqual(scroll.contentSize.height > scroll.bounds.height + 1, scrolls,
                               "page \(step), \(textSize): \(scroll.contentSize) in \(scroll.bounds.size)")
                XCTAssertLessThanOrEqual(scroll.contentSize.width, scroll.bounds.width + 1)
            }
        }
    }

    /// The tour's card grows with its text, but never pushes its buttons off the screen.
    func testTheTourScrollsWithLargeText() throws {
        let onboarding = OnboardingCoordinator()
        onboarding.phase = .tour
        for index in onboarding.steps.indices {
            onboarding.tourIndex = index
            let tour = GeometryReader { screen in
                TourOverlay(onboarding: onboarding, anchors: [:], proxy: screen, selectedTab: .constant(.tracker))
            }
            let normal = try show(tour, .large)
            defer { normal.isHidden = true }
            if let scroll = scrollView(in: normal) {
                XCTAssertLessThanOrEqual(scroll.contentSize.height, scroll.bounds.height + 1, "stop \(index + 1)")
            }
            let large = try show(tour, .accessibility5)
            defer { large.isHidden = true }
            let scroll = try XCTUnwrap(scrollView(in: large), "stop \(index + 1)")
            XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height)
            // Room for the buttons, the card's edge and the space below it.
            let end = scroll.convert(scroll.bounds, to: nil).maxY
            XCTAssertLessThan(end, large.bounds.height - 28 - 18 - 44, "stop \(index + 1)")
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
