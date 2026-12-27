//
//  PrivacyPolicyTests.swift
//  salattrackerTests
//
//  The privacy policy's words, and the cards they are shown on.
//

import SwiftUI
import XCTest
@testable import salattracker

@MainActor
final class PrivacyPolicyTests: XCTestCase {

    private func body(_ title: String) throws -> String {
        try XCTUnwrap(PrivacyPolicy.sections.first { $0.title == title }?.body, title)
    }

    /// Ads may come later, so nothing says that there are none, or that data isn't sold.
    func testItPromisesNothingAboutAdsOrSelling() {
        let everything = PrivacyPolicy.sections.map { $0.title + "\n" + $0.body }.joined(separator: "\n")
            + PrivacyAcceptView.points.map { $0.title + "\n" + $0.detail }.joined(separator: "\n")
        for word in ["advert", #"\bads?\b"#, #"\bsell"#, #"\bsold\b"#, "tracker", "tracking", "analytics", "market"] {
            XCTAssertNil(everything.range(of: word, options: [.regularExpression, .caseInsensitive]), word)
        }
    }

    func testWhatIsStillTrueIsStillThere() throws {
        let use = try body("How We Use Your Information")
        XCTAssertTrue(use.hasPrefix("We use this information only to run the App: to log you in,"))
        XCTAssertTrue(use.hasSuffix("show your friends what you share with them, and keep accounts safe."))
        XCTAssertTrue(try body("Information You Give Us")
            .contains("This can reveal your religion, so we use it only to run the App."))
    }

    /// The cards take the text apart. Together the parts must be every word of it.
    func testEveryWordIsShown() {
        for section in PrivacyPolicy.sections {
            let shown = PrivacyPolicy.paragraphs(of: section.body)
                .map { ($0.isBullet ? "• " : "") + $0.lead + $0.rest }
                .joined(separator: "\n")
            XCTAssertEqual(shown, section.body, section.title)
        }
    }

    func testTheWordsInBold() throws {
        func leads(_ title: String) throws -> [String] {
            PrivacyPolicy.paragraphs(of: try body(title)).map(\.lead)
        }
        XCTAssertEqual(try leads("Overview"), [""])
        XCTAssertEqual(try leads("How We Use Your Information"), [""], "a sentence, not a list")
        XCTAssertEqual(try leads("Information You Give Us").first, "Email address:")
        XCTAssertFalse(try leads("Information You Give Us").contains(""))
        XCTAssertFalse(try leads("Information Collected Automatically").contains(""))
        XCTAssertEqual(try leads("Who Can See It"),
                       ["Friends:", "Widgets:", "Render:", "MongoDB Atlas:", "Resend:", "Apple:", "", "", ""])
        XCTAssertEqual(try leads("Your Choices & Data Deletion"),
                       ["Delete your account", "A few things go a little later:", "",
                        "Change your name, photo and what friends see", "", ""])
    }

    func testEverySectionHasItsOwnIcon() {
        let looks = PrivacyPolicy.sections.map { PrivacyLook.sections[$0.title] }
        XCTAssertFalse(looks.contains { $0 == nil }, "a section without an icon")
        XCTAssertEqual(PrivacyLook.sections.count, PrivacyPolicy.sections.count)
        for (above, below) in zip(looks, looks.dropFirst()) {
            XCTAssertNotEqual(above?.colors, below?.colors, "two of the same colour in a row")
        }
        for look in looks.compactMap({ $0 }) + PrivacyAcceptView.points.map(\.look) {
            guard case .system(let name, _) = look.symbol else { continue }
            XCTAssertNotNil(UIImage(systemName: name), name)
        }
    }

    func testTheEmailAddressCanBeTapped() throws {
        XCTAssertTrue(try body("Contact").contains(PrivacyPolicy.email))
        XCTAssertTrue(try body("Your Choices & Data Deletion").contains(PrivacyPolicy.email))
        XCTAssertEqual(URL(string: "mailto:\(PrivacyPolicy.email)")?.scheme, "mailto")
    }

    /// The short words on the accept page, next to the policy's words that make them true.
    /// When one of these changes, look at the other.
    func testTheAcceptPageSaysNothingThePolicyDoesNot() throws {
        XCTAssertEqual(PrivacyAcceptView.points.map(\.title),
                       ["We never get your location", "Friends see what you share",
                        "Your email stays private", "Delete it any time"])
        let location = try body("Information Collected Automatically")
        XCTAssertTrue(location.contains("your location is used on your device to calculate prayer times"))
        XCTAssertTrue(location.contains("saved on your device and never sent to our servers"))
        let friends = try body("Who Can See It")
        XCTAssertTrue(friends.contains("see your display name, photo, streak and rank."))
        XCTAssertTrue(friends.contains("which of the five daily prayers you marked"))
        XCTAssertTrue(friends.contains("With \(FriendPrivacy.streakOnly.label), they see none of that."))
        XCTAssertTrue(friends.contains("Your email address is never shown to other users."))
        XCTAssertTrue(try body("Your Choices & Data Deletion")
            .contains("Delete your account at any time in the App: open Settings and tap Delete Account."))
    }

    /// White on the darkest and on the lightest part of the sky behind a card.
    func testTheTextIsReadableOnTheCards() {
        for sky in [0x0B112F, 0x3F3068, 0x86596F] {   // the dawn's own colours
            let behind = mix(0x0C1129, 0.64, over: sky)
            let text = mix(0xFFFFFF, 0.86, over: behind)
            XCTAssertGreaterThanOrEqual((luminance(text) + 0.05) / (luminance(behind) + 0.05), 7)
        }
    }

    private func mix(_ top: Int, _ opacity: Double, over bottom: Int) -> Int {
        [16, 8, 0].reduce(0) { sum, shift in
            let a = Double(top >> shift & 0xFF), b = Double(bottom >> shift & 0xFF)
            return sum | Int(a * opacity + b * (1 - opacity)) << shift
        }
    }

    private func luminance(_ hex: Int) -> Double {
        func linear(_ shift: Int) -> Double {
            let c = Double(hex >> shift & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }
}
