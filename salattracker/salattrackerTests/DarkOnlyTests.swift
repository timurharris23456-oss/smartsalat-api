//
//  DarkOnlyTests.swift
//  salattrackerTests
//
//  The app is always dark, whatever the phone or an old saved setting says. The
//  widgets are not: iOS controls how they look.
//

import SwiftUI
import XCTest
@testable import salattracker

@MainActor
final class DarkOnlyTests: XCTestCase {

    private let styleKey = "UIUserInterfaceStyle"

    func testAppIsForcedDark() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: styleKey) as? String, "Dark")
        // What windows, sheets, alerts and the keyboard really get.
        XCTAssertEqual(UIWindow().traitCollection.userInterfaceStyle, .dark)
        XCTAssertEqual(UIAlertController(title: nil, message: nil, preferredStyle: .alert)
            .traitCollection.userInterfaceStyle, .dark)
    }

    func testWidgetsAreNotForcedDark() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widgets = try XCTUnwrap(
            Bundle(url: plugIns.appendingPathComponent("SalatWidgetsExtension.appex")))
        XCTAssertNil(widgets.object(forInfoDictionaryKey: styleKey))
    }

    func testLaunchScreenIsDark() throws {
        let screen = try XCTUnwrap(
            Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        let color = try XCTUnwrap(UIColor(named: try XCTUnwrap(screen["UIColorName"] as? String)))
        for style in [UIUserInterfaceStyle.light, .dark] {
            XCTAssertLessThan(luminance(color, style), 0.02)
        }
    }

    /// Light and Dynamic users: the choice goes, everything else stays.
    func testOldAppearanceSettingIsRemovedAndNothingElse() throws {
        for saved in ["light", "dark", "dynamic"] {
            let suite = "DarkOnlyTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
            let others: [String: Any] = [
                "authUsername": "amina", "prayerRecords_amina": Data("{}".utf8),
                "calcMethod": "karachi", "asrMadhab": "hanafi", "savedLatitude": 38.8,
                "soundEffects": false, "hasCompletedOnboarding": true,
                "acceptedPrivacyVersion": 1, "sharedStreakMilestones": [7, 30],
            ]
            others.forEach { defaults.set($1, forKey: $0) }
            defaults.set(saved, forKey: "appearanceMode")

            SharedMigration.forgetAppearanceSetting(in: defaults)
            SharedMigration.forgetAppearanceSetting(in: defaults)   // every later launch

            let left = try XCTUnwrap(UserDefaults.standard.persistentDomain(forName: suite))
            XCTAssertEqual(left as NSDictionary, others as NSDictionary)
        }
    }

    /// 4.5:1 is the accessibility minimum for normal text.
    func testTextIsReadableOnWhatItSitsOn() {
        let background = Color(hex: 0x1A1510)
        for (text, behind) in [
            (Theme.text, background), (Theme.text, Theme.surface),
            (Theme.subtle, background), (Theme.subtle, Theme.surface),
            (Theme.primary, background), (Theme.primary, Theme.surface),
            (Theme.accent, background), (Theme.accent, Theme.surface),
            (Theme.onFill, Theme.primary), (Theme.onFill, Theme.accent),
            (Theme.onFill, Theme.subtle),   // a button that is off
            (Theme.subtle, Color(.secondarySystemGroupedBackground)),   // hints in Settings
            (.red, background), (.red, Theme.surface),
        ] {
            let pair = [text, behind].map { luminance(UIColor($0), .dark) + 0.05 }
            XCTAssertGreaterThanOrEqual(pair.max()! / pair.min()!, 4.5, "\(text) on \(behind)")
        }
    }

    private func luminance(_ color: UIColor, _ style: UIUserInterfaceStyle) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            .getRed(&r, green: &g, blue: &b, alpha: nil)
        func linear(_ c: CGFloat) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}
