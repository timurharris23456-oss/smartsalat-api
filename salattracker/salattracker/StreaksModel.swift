//
//  StreaksModel.swift
//  salattracker
//
//  The friends behind the SalatStreaks page: loading them, keeping a copy for when
//  there is no internet, and everything that can be done with a friend, a request or
//  a friend code. The page and its sheets share one of these.
//

import Combine
import Foundation

/// What the page asks of the server. AuthManager is the real one.
protocol FriendsService: AnyObject {
    func friends() async throws -> [StreakEntry]
    func friendRequests() async throws -> [FriendRequest]
    /// Answers with the id of the person who was asked.
    func addFriend(code: String) async throws -> String?
    func acceptFriend(_ username: String) async throws
    func declineFriend(_ username: String) async throws
    func removeFriend(_ username: String) async throws
    func reportFriend(_ username: String, reason: String) async throws
    func nudge(username: String, prayer: String) async throws
    func calendar(for username: String, month: String) async throws -> APIClient.FriendCalendar
}

extension AuthManager: FriendsService {}

@MainActor
final class StreaksModel: ObservableObject {
    enum LoadState: Equatable {
        case loading        // nothing to show yet
        case loaded
        case failed         // nothing to show, and no answer
    }

    /// Why the list may be out of date.
    enum Note: Equatable {
        case offline, unreachable

        var text: String {
            switch self {
            case .offline: "No internet. This is your last saved list."
            case .unreachable: "Can't connect right now. This is your last saved list."
            }
        }
    }

    @Published private(set) var friends: [StreakEntry] = []
    @Published private(set) var requests: [FriendRequest] = []
    @Published private(set) var state: LoadState = .loading
    @Published private(set) var note: Note?
    /// Whether the list can say who hasn't prayed today. Not while it waits for the server
    /// with a copy from before on screen, and not with a copy from another day.
    @Published private(set) var knowsToday = false
    /// Something that didn't work, for a moment at the bottom of the page.
    @Published var problem: String?

    private let service: FriendsService
    private let saved: SavedFriends
    private let blocked: BlockedFriends
    private let retryAfter: Duration
    private let noteAfter: Duration
    /// After a fresh list from the server, for the widgets.
    private let onLoaded: ([StreakEntry]) -> Void

    /// Goes up whenever what is on its way no longer counts.
    private var version = 0
    /// The day the list is from, and when the server last gave it.
    private var listDay: String?
    private var answered: Date?

    init(service: FriendsService, account: String, defaults: UserDefaults = .standard,
         folder: URL? = SavedFriends.folder, retryAfter: Duration = .seconds(1.5),
         noteAfter: Duration = .seconds(3), now: Date = Date(),
         onLoaded: @escaping ([StreakEntry]) -> Void = { _ in }) {
        self.service = service
        self.retryAfter = retryAfter
        self.noteAfter = noteAfter
        self.onLoaded = onLoaded
        saved = SavedFriends(account: account, folder: folder)
        blocked = BlockedFriends(account: account, defaults: defaults)
        // The saved list is there at once; the fresh one follows.
        if let copy = saved.load(now: now) {
            friends = copy.friends
            requests = copy.requests
            listDay = copy.day
            state = .loaded
        }
    }

    // MARK: - Loading

    /// Friends and requests. The server may be asleep and need a few tries; meanwhile
    /// whatever is on screen stays, with a note as soon as it has to stand for itself.
    /// `isQuiet` is for trying again without anyone having asked for it.
    func load(now: Date = Date(), isQuiet: Bool = false) async {
        version += 1
        let mine = version
        if friends.isEmpty, state == .failed, !isQuiet { state = .loading }
        // Back after a while: much can have been prayed since.
        if let answered, now.timeIntervalSince(answered) > 10 * 60 { knowsToday = false }
        // Connected to something that leads nowhere, there is no answer at all for a while.
        let silence = Task {
            try await Task.sleep(for: noteAfter)
            if mine == version, state == .loaded, !knowsToday { showSaved(.unreachable, now: now) }
        }
        defer { silence.cancel() }
        for attempt in 0..<4 {
            do {
                let friends = try await service.friends()
                let requests = try? await service.friendRequests()
                guard mine == version, !Task.isCancelled else { return }
                show(friends.filter { !blocked.contains($0.id) }, requests ?? self.requests, now: now)
                return
            } catch {
                guard mine == version, !Task.isCancelled else { return }
                let isOffline = Self.isOffline(error)
                // One hiccup says little about a list that has just come.
                if isOffline || attempt > 0 || !knowsToday { showSaved(isOffline ? .offline : .unreachable, now: now) }
                if isOffline || attempt == 3 {
                    if state != .loaded { state = .failed }
                    return
                }
                try? await Task.sleep(for: retryAfter)
                guard mine == version, !Task.isCancelled else { return }
            }
        }
    }

    /// Until the server answers, the list is the last saved one, and says so.
    private func showSaved(_ note: Note, now: Date) {
        self.note = note
        knowsToday = listDay == DayKey.string(for: now)
    }

    private func show(_ friends: [StreakEntry], _ requests: [FriendRequest], now: Date) {
        // Someone I blocked may ask again. They get a no, and I don't hear about it. So does
        // the request that is left when two people asked each other and one said yes: they
        // are friends already.
        let isUnwanted = { [blocked, ids = Set(friends.map(\.id))] in blocked.contains($0) || ids.contains($0) }
        let unwanted = requests.filter { isUnwanted($0.id) }
        if !unwanted.isEmpty {
            Task { for request in unwanted { try? await service.declineFriend(request.id) } }
        }
        self.friends = friends
        self.requests = requests.filter { !isUnwanted($0.id) }
        state = .loaded
        note = nil
        listDay = DayKey.string(for: now)
        answered = now
        knowsToday = true
        keep(now: now)
        onLoaded(friends)
    }

    private func keep(now: Date = Date()) {
        saved.save(.init(day: DayKey.string(for: now), friends: friends, requests: requests))
    }

    /// Midnight: nobody has prayed yet today, until the server says so.
    func dayChanged(now: Date = Date()) async {
        friends = friends.map { $0.on(DayKey.string(for: now)) }
        knowsToday = false
        await load(now: now)
    }

    private static func isOffline(_ error: Error) -> Bool {
        if case APIClient.APIError.offline = error { true } else { false }
    }

    // MARK: - Friends

    /// Shown as nudged straight away, and taken back if it didn't get through.
    func nudge(_ id: String, for prayer: Prayer, now: Date = Date()) async {
        guard let index = friends.firstIndex(where: { $0.id == id }),
              friends[index].nudgeState(current: prayer) == .nudge(prayer) else { return }
        let friend = friends[index]
        friends[index].nudgedToday.insert(prayer)
        version += 1
        // A server from before 1.5 lets a nudge through once a new day has begun where they
        // are, also for what they prayed on the day it still is here.
        if friend.canNudge == nil,
           case .these(let prayed)? = try? await days(of: id, in: PrayerMonth(containing: now))[DayKey.string(for: now)],
           prayed.contains(prayer) {
            if let index = friends.firstIndex(where: { $0.id == id }) { friends[index].nudgedToday.remove(prayer) }
            problem = "\(friend.name) already prayed \(prayer.name)."
            return
        }
        do {
            try await service.nudge(username: id, prayer: prayer.rawValue)
        } catch APIClient.APIError.server(_, status: 409) {
            // Nudged before, from another phone: it says so now as well.
        } catch APIClient.APIError.server(_, status: 400) {
            // They prayed it in the meantime. The fresh list below shows it.
        } catch APIClient.APIError.server(let message, status: 403) {
            // It is night where they are, or they share only their streak now.
            if let index = friends.firstIndex(where: { $0.id == id }) {
                friends[index].nudgedToday.remove(prayer)
            }
            problem = message
        } catch {
            if let index = friends.firstIndex(where: { $0.id == id }) {
                friends[index].nudgedToday.remove(prayer)
            }
            problem = Self.isOffline(error) ? "No internet. Your nudge wasn't sent."
                                            : "Your nudge wasn't sent. Please try again."
            return
        }
        keep()
        await load()
    }

    enum Farewell: Equatable { case remove, report, block }

    /// Removes a friend from both lists. Reporting sends their photo to be looked at
    /// first. Blocking also keeps away their later requests, on this phone.
    func part(from id: String, _ farewell: Farewell) async {
        guard let index = friends.firstIndex(where: { $0.id == id }) else { return }
        let friend = friends[index]
        friends.remove(at: index)
        version += 1
        do {
            if farewell == .report {
                try await service.reportFriend(id, reason: "Reported from leaderboard")
            }
            try await service.removeFriend(id)
        } catch {
            friends.insert(friend, at: min(index, friends.count))
            problem = Self.isOffline(error) ? "No internet. \(friend.name) is still your friend."
                                            : "That didn't work. Please try again."
            return
        }
        if farewell == .block { blocked.insert(id) }
        keep()
        await load()
    }

    // MARK: - Requests and codes

    /// The card is gone at once, and comes back if it didn't get through.
    func answer(_ request: FriendRequest, accept: Bool) async {
        guard let index = requests.firstIndex(of: request) else { return }
        requests.remove(at: index)
        version += 1
        do {
            if accept {
                try await service.acceptFriend(request.id)
                blocked.remove(request.id)
            } else {
                try await service.declineFriend(request.id)
            }
        } catch APIClient.APIError.server(_, status: 404) {
            // Answered before, from another phone.
        } catch {
            requests.insert(request, at: min(index, requests.count))
            problem = Self.isOffline(error) ? "No internet. Please try again later."
                                            : "That didn't work. Please try again."
            return
        }
        keep()
        await load()
    }

    /// Nil if the request was sent, otherwise what to tell them.
    func add(code: String) async -> String? {
        do {
            // Asking someone I had blocked means I want them back.
            if let id = try await service.addFriend(code: code) { blocked.remove(id) }
            return nil
        } catch APIClient.APIError.unreachable {
            return "Can't connect right now. Please try again."
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Calendar

    /// The days a friend prayed on in this month.
    func days(of id: String, in month: PrayerMonth) async throws -> [String: DayPrayers] {
        let answer = try await service.calendar(for: id, month: month.key)
        return Dictionary(uniqueKeysWithValues: answer.days.map { day, count in
            (day, DayPrayers(count: count, names: answer.prayers?[day]))
        })
    }
}

// MARK: - On this phone

/// The last list from the server, kept in the app's own folder for when there is no
/// internet. It goes when they log out.
struct SavedFriends {
    struct Copy: Codable, Equatable {
        /// The day it is from: what was prayed then says nothing about today.
        var day: String
        var friends: [StreakEntry]
        var requests: [FriendRequest]
    }

    let account: String
    var folder: URL? = SavedFriends.folder

    nonisolated static var folder: URL? { cachesFolder("Friends") }

    private var file: AccountFile<Copy> { AccountFile(account: account, folder: folder) }

    func load(now: Date = Date()) -> Copy? {
        guard var copy = file.load() else { return nil }
        let today = DayKey.string(for: now)
        if copy.day != today { copy.friends = copy.friends.map { $0.on(today) } }
        return copy
    }

    func save(_ copy: Copy) { file.save(copy) }
    func forget() { file.forget() }
}

/// People I blocked. Known only to this phone; adding one again by their code, or
/// accepting them, lets them back in.
struct BlockedFriends {
    let account: String
    var defaults: UserDefaults = .standard

    private var key: String { "blockedFriends_\(account)" }
    private var ids: Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }

    func contains(_ id: String) -> Bool { ids.contains(id) }
    func insert(_ id: String) { defaults.set(ids.union([id]).sorted(), forKey: key) }

    func remove(_ id: String) {
        let left = ids.subtracting([id])
        guard left != ids else { return }
        defaults.set(left.sorted(), forKey: key)
    }
}
