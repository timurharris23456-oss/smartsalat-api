//
//  WidgetSync.swift
//  SalatWidgets
//
//  Marking a prayer from the widget: update the shared records, refresh the
//  widgets, and best-effort sync to the backend with the shared auth token —
//  the same rules as the app (today only, no future prayers).
//

import Foundation
import AppIntents

enum APIBase {
    static var url: URL {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String,
           !raw.isEmpty, let url = URL(string: raw) {
            return url
        }
        return URL(string: "https://smartsalat-api.onrender.com")!
    }
}

enum WidgetSync {
    /// Push the given days to the backend (same payload as the app's PUT).
    /// - Returns: whether the server has them now.
    static func saveRecords(_ records: [String: DayRecord], token: String) async throws -> Bool {
        var request = URLRequest(url: APIBase.url.appendingPathComponent("records"))
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let payload: [String: Any] = records.mapValues { day in
            ["fard": day.fard.map(\.rawValue),
             "sunnah": day.sunnah.map(\.rawValue),
             "witr": day.witr]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["records": payload])
        let (_, response) = try await URLSession.shared.data(for: request)
        return (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
    }
}

enum WidgetMarking {
    /// Toggle today's fard for `prayer`, exactly like the app — but never a
    /// prayer whose time hasn't arrived yet.
    static func toggle(_ prayer: Prayer, now: Date = Date()) async {
        guard let user = SharedStore.username else { return }

        // No marking future prayers.
        let data = WidgetData.load(now: now)
        if let time = data.todayTimes[prayer], time > now { return }

        var records = SharedStore.records(for: user)
        let key = DayKey.string(for: now)
        var record = records[key] ?? DayRecord()
        if record.fard.contains(prayer) {
            record.fard.remove(prayer)
        } else {
            record.fard.insert(prayer)
        }
        records[key] = record
        // Flag the day first: this upload is best effort (the widget gets little
        // time). If it doesn't get through, the app sends it the next time it opens.
        SharedStore.markUnsynced([key], for: user)
        SharedStore.saveRecords(records, for: user)
        WidgetReloader.reload()
        // The app may not be opened again today.
        await StreakReminderScheduler.shared.refresh(records: records, now: now) { evening in
            PrayerTimeService().prayers(on: evening, at: WidgetLocation.coordinate(),
                                        timeZone: WidgetLocation.timeZone())?.isha
        }.value

        if let token = SharedKeychain.token {
            let day = record
            await WidgetUpload.shared.run {
                guard (try? await WidgetSync.saveRecords([key: day], token: token)) == true else { return }
                SharedStore.widgetSent(day, on: key, for: user)
            }
        }
    }
}

/// Interactive-widget intent: tapping a prayer column marks/unmarks it.
@available(iOS 17.0, *)
struct MarkPrayerIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark Prayer"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Prayer") var prayerRaw: String

    init() {}
    init(_ prayer: Prayer) { self.prayerRaw = prayer.rawValue }

    func perform() async throws -> some IntentResult {
        if let prayer = Prayer(rawValue: prayerRaw) {
            await WidgetMarking.toggle(prayer)
        }
        return .result()
    }
}
