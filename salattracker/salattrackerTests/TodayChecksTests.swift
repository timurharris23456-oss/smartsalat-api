//
//  TodayChecksTests.swift
//  salattrackerTests
//
//  The five small circles for today's prayers: each prayer has its own place, a row keeps
//  its height and stays on the screen, VoiceOver names the prayers, and nobody is shown
//  as "prayed nothing" while the list is still on its way.
//

import SwiftUI
import XCTest
@testable import salattracker

@MainActor
final class TodayChecksTests: XCTestCase {

    // MARK: The circles

    /// The colour in the middle of the left half of each circle, beside the check.
    private func colors(_ prayed: Set<Prayer>, isFlat: Bool = false) throws -> [[UInt8]] {
        let renderer = ImageRenderer(content: TodayChecks(prayed: prayed, size: 14, isFlat: isFlat))
        renderer.scale = 10
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 860, "as wide as the dashes were")
        XCTAssertEqual(image.height, 140)
        return try (0..<5).map { try pixel(image, x: $0 * 180 + 25, y: 60) }
    }

    /// Red, green, blue and alpha of one point.
    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: -x, y: y + 1 - image.height, width: image.width, height: image.height))
        return bytes
    }

    func testEachPrayerHasItsOwnCircleFromFajrToIsha() throws {
        XCTAssertEqual(Prayer.allCases, [.fajr, .dhuhr, .asr, .maghrib, .isha])
        for prayer in Prayer.allCases {
            let filled = try colors([prayer]).map { $0[3] == 255 }
            XCTAssertEqual(filled, Prayer.allCases.map { $0 == prayer }, "only \(prayer)")
        }
        XCTAssertEqual(try colors([.fajr, .isha]).map { $0[3] == 255 }, [true, false, false, false, true])
        XCTAssertEqual(try colors([]).map { $0[3] }, [0, 0, 0, 0, 0], "empty inside")
    }

    func testTheGreenOfTheTracker() throws {
        let color = try colors([.asr])[2]
        let light = Tint(hex: 0x52DB74), dark = Tint(hex: 0x37C85A)   // SkyTone.greenLight and .green
        for (value, ends) in zip(color, [(dark.r, light.r), (dark.g, light.g), (dark.b, light.b)]) {
            XCTAssertGreaterThanOrEqual(Double(value) / 255, ends.0 - 0.02)
            XCTAssertLessThanOrEqual(Double(value) / 255, ends.1 + 0.02)
        }
    }

    /// Tinted and clear home screens have one colour, so the shape has to say it.
    func testPrayedAndNotPrayedDifferWithoutColor() throws {
        XCTAssertEqual(try colors([.dhuhr], isFlat: true).map { $0[3] }, [0, 255, 0, 0, 0])
        let renderer = ImageRenderer(content: TodayChecks(prayed: [.fajr], size: 14, isFlat: true))
        renderer.scale = 10
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(try pixel(image, x: 62, y: 91)[3], 0, "the check is a hole, not a second colour")
        XCTAssertGreaterThan(try pixel(image, x: 180 + 5, y: 70)[3], 120, "the outline of Dhuhr")
    }

    // MARK: The rows

    private let maghrib = PrayerMoment.current(.maghrib, ends: nil)

    private func row(_ name: String = "Abdul", _ streak: Int = 12, _ prayed: Set<Prayer> = [.fajr, .dhuhr, .asr],
                     isYou: Bool = false, privacy: FriendPrivacy = .full, isWaiting: Bool = false,
                     isFriday: Bool = false, moment: PrayerMoment? = nil) -> StreakListRow {
        let entry = StreakEntry(id: "f", name: name, streak: streak, completedToday: prayed, isYou: isYou, privacy: privacy)
        return StreakListRow(placed: PlacedEntry(entry: entry, place: 88), moment: moment ?? maghrib, isFriday: isFriday,
                             isWaiting: isWaiting, onOpen: {}, onMark: { _ in }, onNudge: { _ in })
    }

    private func size(_ row: StreakListRow, width: CGFloat, _ textSize: DynamicTypeSize) -> CGSize {
        UIHostingController(rootView: row.dynamicTypeSize(textSize))
            .sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    /// The width of a row on an iPhone SE, an iPhone 16 and a Pro Max.
    private let widths: [CGFloat] = [338, 356, 403]
    private let textSizes: [DynamicTypeSize] = [.xSmall, .large, .xLarge, .xxLarge, .xxxLarge, .accessibility1]

    func testNoRowIsCutOff() {
        for width in widths {
            for textSize in textSizes {
                for name in ["Al", "Abdul", "Muhammad Abdur-Rahman ibn Abdullah"] {
                    for streak in [0, 9, 43, 187, 365] {
                        for isYou in [false, true] {
                            // "Mark" or "Nudge", and once prayed the green check.
                            for prayed in [Set<Prayer>(), Set(Prayer.allCases)] {
                                XCTAssertLessThanOrEqual(size(row(name, streak, prayed, isYou: isYou), width: width, textSize).width,
                                                         width + 0.5, "\(name), \(streak), \(textSize), \(width)")
                            }
                        }
                    }
                }
            }
        }
    }

    func testAllRowsAreEquallyHigh() {
        XCTAssertEqual(size(row(), width: 356, .large).height, 62, accuracy: 0.5, "as high as before")
        for textSize in textSizes {
            // A row without circles, which didn't change.
            let height = size(row(privacy: .streakOnly), width: 338, textSize).height
            for row in [row(), row("Muhammad Abdur-Rahman", 365), row(isYou: true), row("Ahmed", 8, []),
                        row("Ahmed", 8, [], isWaiting: true)] {
                XCTAssertEqual(size(row, width: 338, textSize).height, height, accuracy: 0.5, "\(textSize)")
            }
        }
    }

    // MARK: VoiceOver

    func testVoiceOverNamesThePrayers() {
        func words(_ prayed: Set<Prayer>) -> String { StreakWords.prayed(prayed) }
        XCTAssertEqual(words([.dhuhr, .fajr]), "Fajr and Dhuhr prayed")
        XCTAssertEqual(words([.asr]), "Asr prayed")
        XCTAssertEqual(words([.isha, .fajr, .asr]), "Fajr, Asr, and Isha prayed")
        XCTAssertEqual(words([]), "no prayers yet today")
        XCTAssertEqual(StreakWords.prayed([.dhuhr], isFriday: true), "Jumu'ah prayed")
    }

    func testWhatVoiceOverSaysAboutARow() {
        XCTAssertEqual(row("Abdul", 12, [.fajr, .dhuhr]).spoken,
                       "88th place, Abdul, Silver rank, 12 day streak, Fajr and Dhuhr prayed, Maghrib not yet")
        XCTAssertEqual(row("Abdul", 1, [.fajr, .maghrib]).spoken,
                       "88th place, Abdul, 1 day streak, Fajr and Maghrib prayed")
        XCTAssertEqual(row("Ahmed", 0, []).spoken, "88th place, Ahmed, 0 day streak, no prayers yet today")
        XCTAssertEqual(row("Bilal", 0, [], privacy: .streakOnly).spoken,
                       "88th place, Bilal, 0 day streak, shares only the streak")
        XCTAssertEqual(row("Ahmed", 0, [], isWaiting: true).spoken, "88th place, Ahmed, 0 day streak",
                       "nothing about prayers that nobody knows of")
    }

    // MARK: While the list is on its way

    func testNoEmptyCirclesBeforeTheServerHasAnswered() {
        XCTAssertTrue(row("Ahmed", 8, [], isWaiting: true).isTodayUnknown)
        XCTAssertFalse(row("Ahmed", 8, []).isTodayUnknown, "the server says so: not prayed")
        XCTAssertFalse(row("Abdul", 12, [.fajr], isWaiting: true).isTodayUnknown, "what is known is shown")
        XCTAssertFalse(row("You", 9, [], isYou: true, isWaiting: true).isTodayUnknown, "my own are on this phone")
    }

    // MARK: The widget

    func testTheWidgetOnANewDay() {
        let friend = LeaderEntry(id: "a", name: "Abdul", streak: 12, completedCount: 2, isYou: false,
                                 prayed: [.fajr, .asr], day: "2026-12-27")
        XCTAssertFalse(friend.seen(on: "2026-12-27").isWaiting(on: "2026-12-27"))
        let tomorrow = friend.seen(on: "2026-12-28")
        XCTAssertEqual(tomorrow.prayed, [])
        XCTAssertTrue(tomorrow.isWaiting(on: "2026-12-28"), "nobody knows yet, so no empty circles")
        let sample = LeaderEntry(id: "a", name: "Abdul", streak: 12, completedCount: 1, isYou: false, prayed: [.fajr])
        XCTAssertFalse(sample.isWaiting(on: "2026-12-28"), "the pictures in the widget gallery")
    }
}
