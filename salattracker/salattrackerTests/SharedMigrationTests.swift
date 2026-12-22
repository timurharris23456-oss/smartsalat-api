//
//  SharedMigrationTests.swift
//  salattrackerTests
//
//  Updating from v1.3 must keep the streak, history, settings and login. The
//  "old" side is filled exactly the way v1.3 wrote it (raw JSON and keys), so
//  these tests don't depend on today's encoding code.
//

import XCTest
@testable import salattracker

@MainActor
final class SharedMigrationTests: XCTestCase {

    private var old: UserDefaults!
    private var shared: UserDefaults!
    private var suites: [String] = []
    /// Stand-in for the Keychain; `keychainWorks = false` makes saving fail.
    private var keychain: String?
    private var keychainWorks = true

    override func setUp() {
        super.setUp()
        old = makeSuite("old")
        shared = makeSuite("shared")
        keychain = nil
        keychainWorks = true
    }

    override func tearDown() {
        suites.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) }
        suites = []
        super.tearDown()
    }

    private func makeSuite(_ name: String) -> UserDefaults {
        let suite = "SharedMigrationTests.\(name).\(UUID().uuidString)"
        suites.append(suite)
        return UserDefaults(suiteName: suite)!
    }

    private func migrate() {
        SharedMigration.run(from: old, to: shared) { token in
            if keychainWorks { keychain = token }
            return keychainWorks
        }
    }

    /// The token the app would launch with.
    private var launchToken: String? {
        SharedMigration.unmovedToken(in: old, shared: shared) ?? keychain
    }

    // MARK: v1.3 data

    /// 12 days in a row ending today, then a gap, as v1.3 stored them. The oldest
    /// day has no "witr" key: records from before Witr existed look like that.
    private func v13Records() -> Data {
        var days: [String] = []
        for back in 0..<12 {
            days.append("\"\(key(daysAgo: back))\":{\"fard\":[\"fajr\",\"isha\"],\"sunnah\":[\"dhuhr\"],\"witr\":true}")
        }
        days.append("\"\(key(daysAgo: 20))\":{\"fard\":[\"asr\"],\"sunnah\":[]}")
        return Data("{\(days.joined(separator: ","))}".utf8)
    }

    private func key(daysAgo: Int) -> String {
        DayKey.string(for: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!)
    }

    private let city = Data(#"{"name":"Cairo","country":"Egypt","latitude":30.0444,"longitude":31.2357,"timeZoneID":"Africa/Cairo"}"#.utf8)

    private func fillV13(signedIn: Bool = true) {
        old.set(38.79, forKey: "savedLatitude")
        old.set(-77.19, forKey: "savedLongitude")
        old.set(city, forKey: "selectedCityData")
        old.set("egyptian", forKey: "calcMethod")
        old.set("hanafi", forKey: "asrMadhab")
        old.set(v13Records(), forKey: "prayerRecords_amina")
        if signedIn {
            old.set("amina", forKey: "authUsername")
            old.set("v13-token", forKey: "authToken")
        }
    }

    private func records(for user: String, in defaults: UserDefaults) throws -> [String: DayRecord] {
        let data = try XCTUnwrap(defaults.data(forKey: "prayerRecords_\(user)"))
        return try JSONDecoder().decode([String: DayRecord].self, from: data)
    }

    // MARK: Tests

    func testUpdateKeepsStreakAndHistory() throws {
        fillV13()
        migrate()
        let moved = try records(for: "amina", in: shared)
        XCTAssertEqual(moved, try records(for: "amina", in: old))
        XCTAssertEqual(moved.count, 13)
        XCTAssertEqual(StreakMath.current(records: moved), 12)
        XCTAssertEqual(moved[key(daysAgo: 0)], DayRecord(fard: [.fajr, .isha], sunnah: [.dhuhr], witr: true))
        XCTAssertEqual(moved[key(daysAgo: 20)], DayRecord(fard: [.asr]))
    }

    func testUpdateKeepsLocationAndSettings() throws {
        fillV13()
        migrate()
        XCTAssertEqual(shared.object(forKey: SharedKeys.latitude) as? Double, 38.79)
        XCTAssertEqual(shared.object(forKey: SharedKeys.longitude) as? Double, -77.19)
        XCTAssertEqual(shared.string(forKey: SharedKeys.calcMethod), "egyptian")
        XCTAssertEqual(shared.string(forKey: SharedKeys.asrMadhab), "hanafi")
        let movedCity = try JSONDecoder().decode(City.self, from: XCTUnwrap(shared.data(forKey: SharedKeys.selectedCity)))
        XCTAssertEqual(movedCity.name, "Cairo")
    }

    func testUpdateKeepsLoginAndLeavesNoTokenBehind() {
        fillV13()
        migrate()
        XCTAssertEqual(launchToken, "v13-token")
        XCTAssertEqual(keychain, "v13-token")
        XCTAssertEqual(shared.string(forKey: SharedKeys.username), "amina")
        XCTAssertNil(old.string(forKey: "authToken"), "the login must not stay in UserDefaults")
    }

    func testFailedKeychainSaveKeepsUserSignedInAndRetries() {
        fillV13()
        keychainWorks = false
        migrate()
        XCTAssertEqual(launchToken, "v13-token", "still signed in on this launch")
        XCTAssertNotNil(old.string(forKey: "authToken"), "the only copy must not be dropped")

        migrate()   // next launch, still failing
        XCTAssertEqual(launchToken, "v13-token")

        keychainWorks = true
        migrate()   // next launch, Keychain is back
        XCTAssertEqual(keychain, "v13-token")
        XCTAssertNil(old.string(forKey: "authToken"))
        XCTAssertNil(SharedMigration.unmovedToken(in: old, shared: shared))
    }

    /// Before the first unlock after a restart, every read comes back empty. That
    /// launch must not count as "migrated", or the real data is stranded for good.
    func testUnreadableStorageIsRetriedNextLaunch() throws {
        migrate()
        fillV13()
        migrate()
        XCTAssertEqual(StreakMath.current(records: try records(for: "amina", in: shared)), 12)
        XCTAssertEqual(launchToken, "v13-token")
    }

    /// The Keychain survives deleting the app, so it can hold an older login.
    func testCurrentLoginBeatsALeftoverKeychainToken() {
        keychain = "token-from-an-earlier-install"
        fillV13()
        migrate()
        XCTAssertEqual(launchToken, "v13-token")
    }

    func testSecondLaunchDoesNotUndoNewerChanges() throws {
        fillV13()
        migrate()
        // The user then marks more, changes the method and goes back to GPS.
        let newer = [key(daysAgo: 0): DayRecord(fard: Set(Prayer.allCases))]
        shared.set(try JSONEncoder().encode(newer), forKey: "prayerRecords_amina")
        shared.set("karachi", forKey: SharedKeys.calcMethod)
        shared.removeObject(forKey: SharedKeys.selectedCity)
        migrate()
        XCTAssertEqual(try records(for: "amina", in: shared), newer)
        XCTAssertEqual(shared.string(forKey: SharedKeys.calcMethod), "karachi")
        XCTAssertNil(shared.data(forKey: SharedKeys.selectedCity))
    }

    func testSigningOutDoesNotBringTheOldLoginBack() {
        fillV13()
        keychainWorks = false
        migrate()
        SharedMigration.forgetLegacyToken(in: old, shared: shared)   // what sign out does
        shared.removeObject(forKey: SharedKeys.username)
        keychainWorks = true
        migrate()
        XCTAssertNil(launchToken)
    }

    /// Someone signed out when they updated: their cached days still come along,
    /// for the next time they sign in, and nobody is signed in by surprise.
    func testSignedOutUpdateKeepsCachedHistory() throws {
        fillV13(signedIn: false)
        migrate()
        XCTAssertNil(launchToken)
        XCTAssertEqual(try records(for: "amina", in: shared).count, 13)
        XCTAssertTrue(shared.bool(forKey: SharedKeys.keepBothOnSync(for: "amina")))
    }

    func testRealKeychainSavesAndReadsBack() throws {
        let before = SharedKeychain.token
        defer { SharedKeychain.token = before }
        XCTAssertTrue(SharedKeychain.save("round-trip"))
        XCTAssertEqual(SharedKeychain.token, "round-trip")
        SharedKeychain.token = nil
        XCTAssertNil(SharedKeychain.token)
    }

    /// Delete and reinstall: the Keychain still has the token but the account name
    /// is gone. Looking signed in there would silently save nothing.
    func testReinstallAsksForLoginInsteadOfHalfSigningIn() {
        let token = SharedKeychain.token, username = AppGroup.defaults.string(forKey: SharedKeys.username)
        defer {
            SharedKeychain.token = token
            AppGroup.defaults.set(username, forKey: SharedKeys.username)
        }
        XCTAssertTrue(SharedKeychain.save("orphan"))
        AppGroup.defaults.removeObject(forKey: SharedKeys.username)
        XCTAssertFalse(AuthManager(store: PrayerStore()).isSignedIn)
        XCTAssertNil(SharedKeychain.token)
    }
}
