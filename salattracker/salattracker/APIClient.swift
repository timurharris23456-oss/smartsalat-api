//
//  APIClient.swift
//  salattracker
//
//  Talks to the SmartSalat backend (accounts + record sync).
//

import Foundation

struct APIClient {
    /// The API base URL. Read from the `APIBaseURL` key in Info.plist so you can
    /// point the app at your deployed server without touching code. Falls back to
    /// localhost for simulator development.
    var baseURL: URL = {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String,
           !raw.isEmpty, let url = URL(string: raw) {
            return url
        }
        return URL(string: "https://smartsalat-api.onrender.com")!
    }()

    struct AuthResponse: Codable {
        let token: String
        let username: String
        let friendCode: String?
    }

    struct MeResponse: Codable {
        let username: String
        let friendCode: String
        let avatar: String?
        /// "full" / "streak_only", or nil if the user has never chosen.
        let friendPrivacy: String?
    }

    struct RemoteFriend: Codable {
        let username: String
        let streak: Int
        let completedToday: [String]
        let avatar: String?
        let nudgedToday: [String]?
        /// The friend's privacy mode; "streak_only" means the server has already
        /// withheld their prayer data.
        let privacy: String?
    }

    /// A day's record as the server represents it.
    struct RemoteDay: Codable {
        var fard: [String]
        var sunnah: [String]
        var witr: Bool
    }

    /// A month of a user's daily prayer counts (date -> count) plus the total.
    struct FriendCalendar: Codable {
        let username: String
        let month: String
        let days: [String: Int]
        let total: Int
    }

    enum APIError: LocalizedError {
        case server(String)
        case unreachable

        var errorDescription: String? {
            switch self {
            case .server(let message): message
            case .unreachable: "Can't reach the server. Is it running?"
            }
        }
    }

    // MARK: - Auth

    /// The device's current offset from UTC, in minutes — so the server can
    /// compute the user's local "today" for streaks and friend progress.
    private var tzOffsetMinutes: Int { TimeZone.current.secondsFromGMT() / 60 }

    func register(username: String, password: String) async throws {
        _ = try await send("/register", method: "POST",
                           body: ["username": username, "password": password, "tzOffset": tzOffsetMinutes])
    }

    func login(username: String, password: String) async throws -> AuthResponse {
        let data = try await send("/login", method: "POST",
                                  body: ["username": username, "password": password, "tzOffset": tzOffsetMinutes])
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    func logout(token: String) async {
        _ = try? await send("/logout", method: "POST", body: nil, token: token)
    }

    /// Permanently delete the signed-in account and all its data on the server.
    func deleteAccount(token: String) async throws {
        _ = try await send("/account", method: "DELETE", body: nil, token: token)
    }

    // MARK: - Records

    func fetchRecords(token: String) async throws -> [String: RemoteDay] {
        let data = try await send("/records", method: "GET", body: nil, token: token)
        struct Wrapper: Codable { let records: [String: RemoteDay] }
        return try JSONDecoder().decode(Wrapper.self, from: data).records
    }

    func saveRecords(_ records: [String: RemoteDay], token: String) async throws {
        let payload = records.mapValues { ["fard": $0.fard, "sunnah": $0.sunnah, "witr": $0.witr] as [String: Any] }
        _ = try await send("/records", method: "PUT", body: ["records": payload], token: token)
    }

    // MARK: - Account & friends

    func me(token: String) async throws -> MeResponse {
        let data = try await send("/me", method: "GET", body: nil, token: token)
        return try JSONDecoder().decode(MeResponse.self, from: data)
    }

    /// Set the user's friend-privacy mode ("full" or "streak_only").
    func setFriendPrivacy(_ mode: String, token: String) async throws {
        _ = try await send("/privacy", method: "PUT", body: ["mode": mode], token: token)
    }

    struct UsernameAvailability: Codable {
        let available: Bool
        let reason: String?
    }

    struct UsernameChangeResponse: Codable {
        let token: String
        let username: String
        let friendCode: String?
    }

    /// Live availability check for a candidate username.
    func usernameAvailable(_ username: String, token: String) async throws -> UsernameAvailability {
        let data = try await send("/username-available", method: "GET", body: nil, token: token,
                                  query: [URLQueryItem(name: "username", value: username)])
        return try JSONDecoder().decode(UsernameAvailability.self, from: data)
    }

    /// Rename the account. Returns a fresh token (the old one is invalidated).
    func changeUsername(_ newUsername: String, token: String) async throws -> UsernameChangeResponse {
        let data = try await send("/username", method: "PUT",
                                  body: ["newUsername": newUsername], token: token)
        return try JSONDecoder().decode(UsernameChangeResponse.self, from: data)
    }

    func fetchFriends(token: String) async throws -> [RemoteFriend] {
        let data = try await send("/friends", method: "GET", body: nil, token: token)
        struct Wrapper: Codable { let friends: [RemoteFriend] }
        return try JSONDecoder().decode(Wrapper.self, from: data).friends
    }

    func addFriend(code: String, token: String) async throws {
        _ = try await send("/friends/add", method: "POST", body: ["code": code], token: token)
    }

    func fetchRequests(token: String) async throws -> [String] {
        let data = try await send("/friends/requests", method: "GET", body: nil, token: token)
        struct Wrapper: Codable { let requests: [String] }
        return try JSONDecoder().decode(Wrapper.self, from: data).requests
    }

    func acceptFriend(username: String, token: String) async throws {
        _ = try await send("/friends/accept", method: "POST", body: ["username": username], token: token)
    }

    func declineFriend(username: String, token: String) async throws {
        _ = try await send("/friends/decline", method: "POST", body: ["username": username], token: token)
    }

    func removeFriend(username: String, token: String) async throws {
        _ = try await send("/friends/remove", method: "POST", body: ["username": username], token: token)
    }

    /// Report another user's content (e.g. an objectionable profile photo).
    func reportFriend(username: String, reason: String, token: String) async throws {
        _ = try await send("/friends/report", method: "POST",
                           body: ["username": username, "reason": reason], token: token)
    }

    // MARK: - Push & nudges

    func registerDeviceToken(_ deviceToken: String, token: String) async throws {
        _ = try await send("/device-token", method: "POST",
                           body: ["token": deviceToken], token: token)
    }

    /// Nudge a friend to pray a specific prayer. Throws on the server's limits
    /// (e.g. already nudged today, or they've already prayed it).
    func nudge(username: String, prayer: String, token: String) async throws {
        _ = try await send("/nudge", method: "POST",
                           body: ["username": username, "prayer": prayer], token: token)
    }

    /// A month (YYYY-MM) of a user's prayer counts — yourself or a friend.
    func friendCalendar(username: String, month: String, token: String) async throws -> FriendCalendar {
        let data = try await send("/friends/calendar", method: "GET", body: nil, token: token,
                                  query: [URLQueryItem(name: "username", value: username),
                                          URLQueryItem(name: "month", value: month)])
        return try JSONDecoder().decode(FriendCalendar.self, from: data)
    }

    // MARK: - Profile picture

    /// Upload a profile picture (a small JPEG, base64-encoded for transport).
    func setAvatar(jpeg: Data, token: String) async throws {
        _ = try await send("/avatar", method: "PUT",
                           body: ["avatar": jpeg.base64EncodedString()], token: token)
    }

    func removeAvatar(token: String) async throws {
        _ = try await send("/avatar", method: "DELETE", body: nil, token: token)
    }

    // MARK: - Transport

    @discardableResult
    private func send(_ path: String, method: String, body: [String: Any]?, token: String? = nil,
                      query: [URLQueryItem]? = nil) async throws -> Data {
        var url = baseURL.appendingPathComponent(path)
        if let query, var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.queryItems = query
            url = comps.url ?? url
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw APIError.unreachable
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.unreachable }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw APIError.server(detail ?? "Request failed (\(http.statusCode))")
        }
        return data
    }
}
