//
//  RecordSyncTests.swift
//  salattrackerTests
//
//  A prayer you marked must never disappear because the server was asleep,
//  offline, or answered out of order. Runs the real PrayerStore against a small
//  in-memory server.
//

import XCTest
@testable import salattracker

@MainActor
final class RecordSyncTests: XCTestCase {

    private var user = ""
    private let server = FakeServer.shared
    private var today: String { DayKey.string(for: Date()) }
    private func key(daysAgo: Int) -> String {
        DayKey.string(for: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!)
    }

    override func setUp() async throws {
        user = "test-\(UUID().uuidString)"
        server.reset()
        URLProtocol.registerClass(FakeServer.Handler.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(FakeServer.Handler.self)
        for name in [user, user + "-b"] {
            for key in [SharedKeys.records(for: name), SharedKeys.unsyncedDays(for: name),
                        SharedKeys.keepBothOnSync(for: name), SharedKeys.sentByWidget(for: name)] {
                AppGroup.defaults.removeObject(forKey: key)
            }
        }
    }

    /// Launch the app for `name` (same saved data as the last launch).
    private func launch(_ name: String? = nil) -> PrayerStore {
        let store = PrayerStore()
        store.startSession(username: name ?? user, token: FakeServer.tokenPrefix + (name ?? user))
        return store
    }

    private func eventually(_ what: String, file: StaticString = #filePath, line: UInt = #line,
                            _ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out: \(what)", file: file, line: line)
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(250)) }

    // MARK: Against the server

    func testOfflineMarkSurvivesTheNextLaunch() async {
        server.set([today: ["fajr"]], for: user)
        let first = launch()
        await eventually("first sync") { first.record(for: Date()).fard == [.fajr] }
        server.uploadsFail = true
        first.toggleFard(.dhuhr)
        await eventually("failed upload") { self.server.uploads > 0 }
        await settle()

        server.uploadsFail = false
        let second = launch()
        await eventually("upload after relaunch") { self.server.fard(self.today, for: self.user) == ["fajr", "dhuhr"] }
        XCTAssertEqual(second.record(for: Date()).fard, [.fajr, .dhuhr])
        await eventually("nothing left to send") { SharedStore.unsyncedDays(for: self.user).isEmpty }
    }

    /// Render can take most of a minute to wake up: the first download then
    /// answers with data from before the prayer was marked.
    func testMarkMadeWhileServerWakesUpIsKept() async {
        server.set([today: []], for: user)
        server.downloadDelay = 0.6
        let store = launch()
        try? await Task.sleep(for: .milliseconds(150))   // the download is on its way
        store.toggleFard(.fajr)
        try? await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(store.record(for: Date()).fard, [.fajr])
        XCTAssertEqual(server.fard(today, for: user), ["fajr"])
        XCTAssertEqual(store.streak, 1)
    }

    /// Marked on another phone with the same account while the app was in the background.
    func testComingBackToTheAppBringsWhatAnotherPhoneMarked() async {
        server.set([today: ["fajr"]], for: user)
        let store = launch()
        await eventually("first sync") { store.record(for: Date()).fard == [.fajr] }
        await settle()
        server.set([today: ["fajr", "dhuhr"]], for: user)
        store.adoptSharedRecords(now: Date().addingTimeInterval(30))
        await settle()
        XCTAssertEqual(store.record(for: Date()).fard, [.fajr], "not again within a minute")
        store.adoptSharedRecords(now: Date().addingTimeInterval(90))
        await eventually("the other phone's mark") { store.record(for: Date()).fard == [.fajr, .dhuhr] }
    }

    func testWidgetMarkIsNotOverwrittenByTheAppsSync() async {
        server.set([today: ["fajr"]], for: user)
        // What the widget leaves behind when its own upload didn't get through.
        SharedStore.markUnsynced([today], for: user)
        SharedStore.saveRecords([today: DayRecord(fard: [.fajr, .dhuhr])], for: user)
        let store = launch()
        await eventually("widget mark uploaded") { self.server.fard(self.today, for: self.user) == ["fajr", "dhuhr"] }
        XCTAssertEqual(store.record(for: Date()).fard, [.fajr, .dhuhr])
    }

    /// Marked in the widget, then more on the iPad: opening the app here may not send the
    /// widget's older version of the day once more.
    func testWhatTheWidgetHasSentDoesntOverwriteAnotherDevice() async {
        let marked = DayRecord(fard: [.fajr, .dhuhr])
        SharedStore.markUnsynced([today], for: user)
        SharedStore.saveRecords([today: marked], for: user)
        SharedStore.widgetSent(marked, on: today, for: user, now: Date().addingTimeInterval(-60))
        server.set([today: ["fajr", "dhuhr", "asr"]], for: user)
        let store = launch()
        await eventually("the iPad's mark") { store.record(for: Date()).fard == [.fajr, .dhuhr, .asr] }
        await settle()
        XCTAssertEqual(server.fard(today, for: user), ["fajr", "dhuhr", "asr"])
    }

    /// Tapped again before the server answered: the newer mark still has to be sent.
    func testAWidgetMarkChangedWhileSendingIsStillSent() async {
        server.set([today: ["fajr"]], for: user)
        SharedStore.markUnsynced([today], for: user)
        SharedStore.saveRecords([today: DayRecord(fard: [.fajr, .dhuhr])], for: user)
        SharedStore.widgetSent(DayRecord(fard: [.fajr]), on: today, for: user)
        XCTAssertEqual(SharedStore.unsyncedDays(for: user), [today])
        _ = launch()
        await eventually("the newer mark") { self.server.fard(self.today, for: self.user) == ["fajr", "dhuhr"] }
    }

    /// The app asks a slow server, and meanwhile the widget gets a mark through: the
    /// app's answer is older than that.
    func testAnAnswerFromBeforeTheWidgetsMarkDoesntTakeItAway() async {
        server.set([today: ["fajr"]], for: user)
        SharedStore.saveRecords([today: DayRecord(fard: [.fajr])], for: user)
        server.downloadDelay = 0.6
        let store = launch()
        try? await Task.sleep(for: .milliseconds(200))   // the answer is on its way
        let marked = DayRecord(fard: [.fajr, .dhuhr])
        SharedStore.markUnsynced([today], for: user)
        SharedStore.saveRecords([today: marked], for: user)
        SharedStore.widgetSent(marked, on: today, for: user)
        try? await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(store.record(for: Date()).fard, [.fajr, .dhuhr])
        XCTAssertEqual(server.fard(today, for: user), ["fajr", "dhuhr"])
    }

    /// Saving a day in History marks several prayers at once. If those uploads
    /// overlapped, a slow early one could overwrite the later, complete one.
    func testQuickMarksNeverOverlapOnTheServer() async {
        let store = launch()
        await settle()
        server.uploadDelays = [0.4, 0, 0, 0, 0]
        Prayer.allCases.forEach { store.toggleFard($0) }
        await eventually("all five on the server") { self.server.fard(self.today, for: self.user).count == 5 }
        await settle()
        XCTAssertEqual(server.fard(today, for: user).count, 5)
        XCTAssertEqual(server.mostUploadsAtOnce, 1)
    }

    /// v1.3 kept no list of unsent days, so after updating, days and marks that
    /// only this phone has must be kept and sent.
    func testFirstSyncAfterUpdatingKeepsBothSides() async {
        let yesterday = key(daysAgo: 1), before = key(daysAgo: 2)
        server.set([today: ["fajr"], before: ["fajr", "isha"]], for: user)
        SharedStore.saveRecords([today: DayRecord(fard: [.dhuhr]), yesterday: DayRecord(fard: [.isha]),
                                 before: DayRecord(fard: [.fajr, .isha])], for: user)
        AppGroup.defaults.set(true, forKey: SharedKeys.keepBothOnSync(for: user))
        let store = launch()
        await eventually("merge uploaded") {
            self.server.fard(self.today, for: self.user) == ["fajr", "dhuhr"]
                && self.server.fard(yesterday, for: self.user) == ["isha"]
        }
        XCTAssertEqual(store.streak, 3)
        XCTAssertFalse(AppGroup.defaults.bool(forKey: SharedKeys.keepBothOnSync(for: user)))
    }

    func testSwitchingAccountsNeverMixesRecords() async {
        server.set([key(daysAgo: 3): ["fajr"]], for: user)
        server.downloadDelay = 0.4
        let store = launch()
        store.endSession()
        store.startSession(username: user + "-b", token: FakeServer.tokenPrefix + user + "-b")
        try? await Task.sleep(for: .milliseconds(900))
        XCTAssertTrue(store.records.isEmpty)
        XCTAssertTrue(SharedStore.records(for: user + "-b").isEmpty)
    }

    /// Fixing a missed day in History joins the two runs into one streak.
    func testFixingAMissedDayRestoresTheStreak() async {
        var days: [String: [String]] = [:]
        for back in 0..<10 where back != 4 { days[key(daysAgo: back)] = ["fajr"] }
        server.set(days, for: user)
        let store = launch()
        await eventually("synced") { store.streak == 4 }
        store.toggleFard(.isha, on: Calendar.current.date(byAdding: .day, value: -4, to: Date())!)
        XCTAssertEqual(store.streak, 10)
        await eventually("fix uploaded") { self.server.fard(self.key(daysAgo: 4), for: self.user) == ["isha"] }
    }

    // MARK: Merge rules

    private func merge(_ local: [String: DayRecord], _ remote: [String: DayRecord],
                       unsynced: Set<String> = [], keepBoth: Bool = false) -> RecordMerge.Result {
        RecordMerge.merge(local: local, remote: remote, unsynced: unsynced, keepBoth: keepBoth)
    }

    func testServerWinsForDaysAlreadySynced() {
        let result = merge(["d": DayRecord(fard: [.fajr])], ["d": DayRecord(fard: [.fajr, .asr])])
        XCTAssertEqual(result, .init(records: ["d": DayRecord(fard: [.fajr, .asr])], toUpload: []))
    }

    func testUnsyncedUnmarkWins() {
        let result = merge(["d": DayRecord()], ["d": DayRecord(fard: [.fajr])], unsynced: ["d"])
        XCTAssertEqual(result, .init(records: ["d": DayRecord()], toUpload: ["d"]))
    }

    func testLocalOnlyAndRemoteOnlyDaysAreBothKept() {
        let result = merge(["a": DayRecord(fard: [.fajr])], ["b": DayRecord(fard: [.isha])])
        XCTAssertEqual(Set(result.records.keys), ["a", "b"])
        XCTAssertEqual(result.toUpload, ["a"])
    }
}

/// A tiny stand-in for the records API, reached through URLSession.shared for
/// requests that carry a test token. Everything else goes to the network as usual.
final class FakeServer: @unchecked Sendable {
    static let shared = FakeServer()
    static let tokenPrefix = "fake-token:"

    private let lock = NSLock()
    private var days: [String: [String: [String]]] = [:]   // user → day → fard
    private var _downloadDelay = 0.0, _uploadsFail = false, _uploadDelays: [Double] = []
    private var _uploads = 0, active = 0, _mostUploadsAtOnce = 0

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    var downloadDelay: Double { get { locked { _downloadDelay } } set { locked { _downloadDelay = newValue } } }
    var uploadsFail: Bool { get { locked { _uploadsFail } } set { locked { _uploadsFail = newValue } } }
    var uploadDelays: [Double] { get { locked { _uploadDelays } } set { locked { _uploadDelays = newValue } } }
    var uploads: Int { locked { _uploads } }
    var mostUploadsAtOnce: Int { locked { _mostUploadsAtOnce } }

    func reset() {
        locked {
            days = [:]; _downloadDelay = 0; _uploadsFail = false; _uploadDelays = []
            _uploads = 0; active = 0; _mostUploadsAtOnce = 0
        }
    }
    func set(_ value: [String: [String]], for user: String) { locked { days[user] = value } }
    func fard(_ day: String, for user: String) -> Set<String> { locked { Set(days[user]?[day] ?? []) } }

    /// Work out the answer to a request and when to deliver it. Downloads are
    /// read on arrival (so a slow one is out of date); uploads apply when done.
    fileprivate func handle(method: String, user: String, body: Data,
                            reply: @escaping @Sendable (Int, Data) -> Void) {
        if method == "GET" {
            let (snapshot, delay) = locked { (days[user] ?? [:], _downloadDelay) }
            let records = snapshot.mapValues { ["fard": $0, "sunnah": [], "witr": false] as [String: Any] }
            let data = try! JSONSerialization.data(withJSONObject: ["records": records])
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { reply(200, data) }
            return
        }
        let (fails, delay) = locked { () -> (Bool, Double) in
            _uploads += 1; active += 1
            _mostUploadsAtOnce = max(_mostUploadsAtOnce, active)
            return (_uploadsFail, _uploadDelays.isEmpty ? 0 : _uploadDelays.removeFirst())
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            locked {
                active -= 1
                guard !fails, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                      let records = json["records"] as? [String: [String: Any]] else { return }
                for (day, record) in records {
                    days[user, default: [:]][day] = record["fard"] as? [String] ?? []
                }
            }
            reply(fails ? 503 : 200, Data("{}".utf8))
        }
    }

    final class Handler: URLProtocol, @unchecked Sendable {
        private static func user(_ request: URLRequest) -> String? {
            guard let auth = request.value(forHTTPHeaderField: "Authorization"),
                  auth.hasPrefix("Bearer " + FakeServer.tokenPrefix) else { return nil }
            return String(auth.dropFirst(("Bearer " + FakeServer.tokenPrefix).count))
        }
        override class func canInit(with request: URLRequest) -> Bool { user(request) != nil }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                    body.append(contentsOf: buffer[..<count])
                }
                stream.close()
            }
            let url = request.url!
            FakeServer.shared.handle(method: request.httpMethod ?? "GET", user: Self.user(request)!, body: body) { status, data in
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            }
        }
    }
}

/// A prayer marked in a widget: the server gets it, but the widget doesn't wait for a slow one.
@MainActor
final class WidgetUploadTests: XCTestCase {

    /// What happened to the uploads, in order.
    private actor Diary {
        private(set) var lines: [String] = []
        func write(_ line: String) { lines.append(line) }
    }

    private func has(_ line: String, in diary: Diary, within seconds: Double) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await diary.lines.contains(line) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    func testATapDoesntWaitForAServerThatDoesntAnswer() async {
        let start = Date()
        await WidgetUpload().run { try? await Task.sleep(for: .seconds(6)) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testTheUploadGoesOnAfterTheWidgetIsDrawnAgain() async {
        let diary = Diary()
        await WidgetUpload().run(patience: .milliseconds(50)) {
            try? await Task.sleep(for: .milliseconds(600))
            await diary.write(Task.isCancelled ? "stopped" : "sent")
        }
        let atOnce = await diary.lines
        XCTAssertEqual(atOnce, [], "it was drawn before the answer")
        let sent = await has("sent", in: diary, within: 5)
        XCTAssertTrue(sent)
    }

    func testAnAnswerIsWaitedForWhenItComesQuickly() async {
        let diary = Diary(), start = Date()
        await WidgetUpload().run(patience: .seconds(20)) { await diary.write("sent") }
        let lines = await diary.lines
        XCTAssertEqual(lines, ["sent"])
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    /// Marked and taken away again at once: the server must end with the second.
    func testANewerTapReplacesTheOneStillUnderWay() async {
        let diary = Diary(), uploads = WidgetUpload()
        await uploads.run(patience: .milliseconds(50)) {
            do { try await Task.sleep(for: .seconds(5)); await diary.write("first sent") } catch { await diary.write("first stopped") }
        }
        await uploads.run(patience: .seconds(20)) { await diary.write("second sent") }
        let lines = await diary.lines
        XCTAssertEqual(lines, ["first stopped", "second sent"])
    }
}
