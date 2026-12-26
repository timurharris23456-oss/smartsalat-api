//
//  WidgetLookTests.swift
//  salattrackerTests
//
//  What the home screen widgets say about my streak, and that white text is easy to read on
//  every one of their skies.
//

import XCTest
@testable import salattracker

@MainActor
final class WidgetLookTests: XCTestCase {

    // MARK: The streak widget

    private func mine(_ streak: Int, today: Set<Prayer> = [.fajr], had: Bool = false) -> MyStreak {
        MyStreak(streak: streak, today: today, hadStreak: had)
    }

    func testDaysToTheNextRank() {
        XCTAssertEqual(mine(1).widgetLine, "2 days to Bronze")
        XCTAssertEqual(mine(2).widgetLine, "1 day to Bronze")
        XCTAssertEqual(mine(43).widgetLine, "17 days to Platinum")
        XCTAssertEqual(mine(64).widgetLine, "36 days to Emerald")
        XCTAssertEqual(mine(364).widgetLine, "1 day to Legend")
    }

    // On the day a rank is reached, the way to the one after it begins.
    func testEveryRankPointsToTheNext() {
        for rank in StreakRank.allCases where rank != .starter {
            let mine = mine(rank.days)
            if let next = rank.next {
                XCTAssertEqual(mine.widgetLine, "\(StreakWords.days(next.days - rank.days)) to \(next.name)")
                XCTAssertEqual(mine.widgetBadge, next)
                XCTAssertLessThan(mine.ring, 1)
            } else {
                XCTAssertEqual(rank, .legend)
            }
        }
    }

    func testLegendIsTheTop() {
        for streak in [365, 366, 1_365] {
            XCTAssertEqual(mine(streak).widgetLine, "Top rank")
            XCTAssertEqual(mine(streak).widgetBadge, .legend)
            XCTAssertEqual(mine(streak).ring, 1)
        }
    }

    func testDarkFlameUntilIPray() {
        let waiting = mine(42, today: [])
        XCTAssertFalse(waiting.isLit)
        XCTAssertEqual(waiting.widgetLine, "Pray to keep it")
        XCTAssertEqual(waiting.widgetBadge, .platinum)
        XCTAssertEqual(StreakLook.of(waiting), .dusk)
        XCTAssertTrue(mine(43, today: [.isha]).isLit)
        // A Legend's flame goes out as well.
        XCTAssertEqual(mine(400, today: []).widgetLine, "Pray to keep it")
    }

    func testNoStreak() {
        for had in [true, false] {
            let none = mine(0, today: [], had: had)
            XCTAssertFalse(none.isLit)
            XCTAssertEqual(none.widgetLine, "Pray to start")
            XCTAssertEqual(none.widgetBadge, .bronze)
            XCTAssertEqual(none.ring, 0)
        }
    }

    // MARK: Easy to read

    func testWhiteTextIsReadableOnEverySky() {
        for phase in SkyPhase.allCases {
            for stop in WidgetLook.sky(phase) where stop.at <= WidgetLook.textEnd {
                XCTAssertGreaterThanOrEqual(stop.tint.contrastWithWhite, 4.5, "\(phase) at \(stop.at)")
            }
        }
    }

    func testWhiteTextIsReadableOnEveryRank() {
        for look in StreakRank.allCases.map({ StreakLook.of($0) }) + [.dusk] {
            for stop in WidgetLook.rank(look) {
                XCTAssertGreaterThanOrEqual(stop.tint.contrastWithWhite, 4.5)
            }
        }
    }

    func testSkiesGoFromTopToBottom() {
        for phase in SkyPhase.allCases {
            let places = WidgetLook.sky(phase).map(\.at)
            XCTAssertEqual(places, places.sorted())
            XCTAssertEqual(places.first, 0)
            XCTAssertEqual(places.last, 1)
        }
    }

    // MARK: Stars

    func testNoStarsBehindText() {
        let widgets = [WidgetLook.nextStars, WidgetLook.progressStars, WidgetLook.streakStars,
                       WidgetLook.todayStars, WidgetLook.friendsStars, WidgetLook.fullDayStars]
        for stars in widgets {
            for phase in SkyPhase.allCases {
                let spots = stars.spots(for: phase)
                XCTAssertFalse(spots.contains { spot in stars.areas.contains { $0.contains(spot) } })
                XCTAssertTrue(spots.allSatisfy { (0...1).contains($0.x) && (0...stars.maxY).contains($0.y) })
            }
            XCTAssertGreaterThanOrEqual(stars.spots(for: .isha).count, 4)
            XCTAssertTrue(stars.spots(for: .dhuhr).isEmpty)
            XCTAssertTrue(stars.spots(for: .asr).isEmpty)
        }
    }
}
