import UserNotifications
import CoreLocation

final class NotificationScheduler {
    static let shared = NotificationScheduler()

    enum Permission { case allowed, notAsked, off }

    private let list: any NotificationList
    private var last: Task<Void, Never>?

    init(list: any NotificationList = UNUserNotificationCenter.current()) { self.list = list }

    /// Ask for permission to send prayer-time alerts. Returns whether granted.
    @discardableResult
    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func permission() async -> Permission {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .off
        default: .allowed
        }
    }

    /// Schedule a local notification at each upcoming prayer time for the next
    /// `days` days. Re-run whenever times change; it takes the place of the ones
    /// waiting, but leaves the streak reminder alone.
    @discardableResult
    func rescheduleUpcoming(service: PrayerTimeService,
                            coordinate: CLLocationCoordinate2D,
                            timeZone: TimeZone = .current,
                            days: Int = 7) -> Task<Void, Never> {
        let requests = Self.requests(service: service, coordinate: coordinate, timeZone: timeZone, days: days)
        let keep = Set(requests.map(\.identifier) + [StreakReminder.id])
        let previous = last
        let list = list
        let task = Task {
            // One after the other, so that the newest times are the ones that stay.
            await previous?.value
            list.removeWaiting(await list.waitingIDs().filter { !keep.contains($0) })
            for request in requests { try? await list.add(request) }
        }
        last = task
        return task
    }

    /// What a prayer's notification says. The tutorial shows it, too.
    static func words(for prayer: String) -> (title: String, body: String) {
        (prayer, "\(prayer) has arrived! Complete it and Allah will reward you!")
    }

    static func requests(service: PrayerTimeService, coordinate: CLLocationCoordinate2D,
                         timeZone: TimeZone, days: Int, now: Date = Date()) -> [UNNotificationRequest] {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        var requests: [UNNotificationRequest] = []

        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  let prayers = service.prayers(on: day, at: coordinate, timeZone: timeZone) else { continue }

            let isFriday = IslamicDay.isFriday(day, in: timeZone)

            for prayer in prayers.all where prayer.name != "Sunrise" {
                guard prayer.time > now else { continue }

                // On Fridays the midday prayer is shown as Jumu'ah / Dhuhr.
                let label = (isFriday && prayer.name == "Dhuhr") ? "Jumu'ah / Dhuhr" : prayer.name

                let content = UNMutableNotificationContent()
                (content.title, content.body) = words(for: label)
                content.sound = .default

                var comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: prayer.time)
                comps.timeZone = timeZone   // fire at the right instant even for a selected city
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let id = "\(prayer.name)-\(comps.year!)-\(comps.month!)-\(comps.day!)"

                requests.append(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
        return requests
    }
}
