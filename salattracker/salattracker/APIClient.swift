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

    /// Response from logging in with email-or-username (/auth/login).
    struct AuthLoginResponse: Codable {
        let token: String
        let username: String            // hidden internal id
        let friendCode: String?
        let email: String?
        let emailVerified: Bool?
        let displayName: String?
        /// True for older accounts that haven't attached a verified email yet.
        let needsEmailSetup: Bool?
    }

    /// Response from completing email sign-up (/signup/verify).
    struct SignupVerifyResponse: Codable {
        let token: String
        let username: String
        let friendCode: String?
        let email: String?
        let needsDisplayName: Bool?
    }

    /// Response from verifying an attached email (/email/verify).
    struct EmailVerifyResponse: Codable {
        let email: String
        let emailVerified: Bool
    }

    struct MeResponse: Codable {
        let username: String            // hidden internal id
        let friendCode: String
        let avatar: String?
        /// "full" / "streak_only", or nil if the user has never chosen.
        let friendPrivacy: String?
        /// What friends see now, chosen or not. Nil from a server before 1.5.
        let friendsSee: String?
        let email: String?
        let emailVerified: Bool
        /// What other users see; nil until the user has picked one.
        let displayName: String?
        /// How they can log in. Nil from a server that doesn't know Apple yet.
        let hasPassword: Bool?
        let usesApple: Bool?
        /// The newest privacy policy they accepted, as far as the server was told.
        let policyVersion: Int?
        /// Minutes from UTC, as the server has it. Nil from an older server.
        let tzOffset: Int?
    }

    /// Response from Continue with Apple (/auth/apple).
    struct AppleLoginResponse: Codable {
        let token: String
        let username: String            // hidden internal id
        let friendCode: String?
        let email: String?
        let emailVerified: Bool
        let displayName: String?
        let needsDisplayName: Bool
        let hasPassword: Bool
    }

    struct RemoteFriend: Codable {
        let username: String            // stable id, used for actions
        let displayName: String?        // what's shown (falls back to username)
        let streak: Int
        let completedToday: [String]
        let avatar: String?
        let nudgedToday: [String]?
        /// The friend's privacy mode; "streak_only" means the server has already
        /// withheld their prayer data.
        let privacy: String?
        // Nil from a server before 1.5, and for "streak_only":
        /// The day that is today where they are ("2026-12-28").
        let today: String?
        /// Whether their clock shows the same time as mine.
        let sameClock: Bool?
        /// What they can be nudged for right now, by their own clock.
        let canNudge: [String]?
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
        /// Which ones, for the same days. Older servers send only how many.
        var prayers: [String: [String]]?
    }

    enum APIError: LocalizedError {
        case server(String, status: Int)
        case unreachable
        /// The phone itself has no connection.
        case offline

        var errorDescription: String? {
            switch self {
            case .server(let message, _): message
            case .offline: "You're offline. Check your connection and try again."
            case .unreachable: "Can't reach the server. Is it running?"
            }
        }
    }

    // MARK: - Auth

    /// The device's current offset from UTC, in minutes — so the server can
    /// compute the user's local "today" for streaks and friend progress.
    var tzOffsetMinutes: () -> Int = { TimeZone.current.secondsFromGMT() / 60 }

    /// Start email sign-up: validates the email + password and sends a 6-digit
    /// verification code to the address. The account isn't created until the
    /// code is verified.
    func signupStart(email: String, password: String) async throws {
        _ = try await send("/signup/start", method: "POST",
                           body: ["email": email, "password": password])
    }

    /// Verify the sign-up code. Creates the account and returns a session token.
    func signupVerify(email: String, code: String) async throws -> SignupVerifyResponse {
        let data = try await send("/signup/verify", method: "POST",
                                  body: ["email": email, "code": code,
                                         "tzOffset": tzOffsetMinutes()])
        return try JSONDecoder().decode(SignupVerifyResponse.self, from: data)
    }

    /// Resend a verification code. `purpose` is "signup" or "reset".
    func resendCode(email: String, purpose: String) async throws {
        _ = try await send("/verify/resend", method: "POST",
                           body: ["email": email, "purpose": purpose])
    }

    /// Log in with an email address or a username, plus the password.
    func authLogin(identifier: String, password: String) async throws -> AuthLoginResponse {
        let data = try await send("/auth/login", method: "POST",
                                  body: ["identifier": identifier, "password": password,
                                         "tzOffset": tzOffsetMinutes()])
        return try JSONDecoder().decode(AuthLoginResponse.self, from: data)
    }

    /// A one-time number from the server, for one sign-in with Apple.
    func appleNonce() async throws -> String {
        let data = try await send("/auth/apple/nonce", method: "POST", body: nil)
        struct R: Codable { let nonce: String }
        return try JSONDecoder().decode(R.self, from: data).nonce
    }

    /// Log in or sign up with Apple. Who it is, the server reads from the signed
    /// token alone.
    func appleLogin(_ proof: AppleProof) async throws -> AppleLoginResponse {
        let data = try await send("/auth/apple", method: "POST",
                                  body: Self.body(of: proof, adding: ["tzOffset": tzOffsetMinutes()]))
        return try JSONDecoder().decode(AppleLoginResponse.self, from: data)
    }

    private static func body(of proof: AppleProof, adding more: [String: Any] = [:]) -> [String: Any] {
        ["identityToken": proof.identityToken, "nonce": proof.nonce,
         "authorizationCode": proof.authorizationCode].merging(more) { old, _ in old }
    }

    /// Set the signed-in user's display name (what other users see).
    func setDisplayName(_ name: String, token: String) async throws -> String {
        let data = try await send("/display-name", method: "POST",
                                  body: ["displayName": name], token: token)
        struct R: Codable { let displayName: String }
        return try JSONDecoder().decode(R.self, from: data).displayName
    }

    /// Request a password-reset code be emailed. Always succeeds (so it can't be
    /// used to probe which emails exist).
    func forgotPassword(email: String) async throws {
        _ = try await send("/password/forgot", method: "POST", body: ["email": email])
    }

    /// Reset the password using the emailed code.
    func resetPassword(email: String, code: String, newPassword: String) async throws {
        _ = try await send("/password/reset", method: "POST",
                           body: ["email": email, "code": code, "newPassword": newPassword])
    }

    /// Change the signed-in user's password (requires the current one).
    func changePassword(currentPassword: String, newPassword: String, token: String) async throws {
        _ = try await send("/password", method: "PUT",
                           body: ["currentPassword": currentPassword, "newPassword": newPassword],
                           token: token)
    }

    /// Attach + send a code to an email for an existing (username-only) account.
    func startEmail(_ email: String, token: String) async throws {
        _ = try await send("/email/start", method: "POST", body: ["email": email], token: token)
    }

    /// Verify the code for an attached email, marking it verified.
    func verifyEmail(code: String, token: String) async throws -> EmailVerifyResponse {
        let data = try await send("/email/verify", method: "POST", body: ["code": code], token: token)
        return try JSONDecoder().decode(EmailVerifyResponse.self, from: data)
    }

    /// Answers whether the server knows it now. If not, it has to be told again later.
    func logout(token: String) async -> Bool {
        do {
            _ = try await send("/logout", method: "POST", body: nil, token: token)
            return true
        } catch APIError.server(_, let status) {
            return status < 500   // it doesn't know this login any more
        } catch {
            return false
        }
    }

    /// Permanently delete the signed-in account and all its data on the server.
    func deleteAccount(token: String) async throws {
        _ = try await send("/account", method: "DELETE", body: nil, token: token)
    }

    /// The same for an account without a password, once its owner confirmed with
    /// Apple. The server also tells Apple to forget the link.
    func deleteAccount(confirmedBy proof: AppleProof, token: String) async throws {
        _ = try await send("/auth/apple/delete-account", method: "POST",
                           body: Self.body(of: proof), token: token)
    }

    // MARK: - App config (update gate)

    struct AppConfig: Codable {
        let minVersion: String
        let latestVersion: String
        let updateUrl: String
    }

    /// The client update gate. A public endpoint (no auth required).
    func appConfig() async throws -> AppConfig {
        let data = try await send("/app-config", method: "GET", body: nil)
        return try JSONDecoder().decode(AppConfig.self, from: data)
    }

    // MARK: - Announcement (one-time popup)

    /// A server-controlled one-time announcement. All fields are optional; an
    /// empty response (`{}`) or a missing/blank `id` means "no announcement".
    struct Announcement: Codable {
        let id: String?
        let title: String?
        let message: String?
        let buttonText: String?
        let link: String?
    }

    /// Fetch the current announcement (public, no auth). Returns a value with a
    /// nil/empty `id` when there's nothing to show.
    func announcement() async throws -> Announcement {
        let data = try await send("/announcement", method: "GET", body: nil)
        return try JSONDecoder().decode(Announcement.self, from: data)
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

    /// Save which version of the privacy policy this account accepted.
    func acceptPolicy(version: Int, token: String) async throws {
        _ = try await send("/privacy/accepted", method: "PUT", body: ["version": version], token: token)
    }

    /// Save this phone's minutes from UTC, for someone who stays logged in.
    func setTimeZone(offset: Int, token: String) async throws {
        _ = try await send("/time-zone", method: "PUT", body: ["tzOffset": offset], token: token)
    }

    func fetchFriends(token: String) async throws -> [RemoteFriend] {
        let data = try await send("/friends", method: "GET", body: nil, token: token)
        struct Wrapper: Codable { let friends: [RemoteFriend] }
        return try JSONDecoder().decode(Wrapper.self, from: data).friends
    }

    /// Answers with the username that was asked.
    func addFriend(code: String, token: String) async throws -> String? {
        let data = try await send("/friends/add", method: "POST", body: ["code": code], token: token)
        struct R: Codable { let requested: String? }
        return try? JSONDecoder().decode(R.self, from: data).requested
    }

    /// People who've requested to be your friend. The server returns a list of
    /// stable usernames plus a map of each to its display name.
    func fetchRequests(token: String) async throws -> [FriendRequest] {
        let data = try await send("/friends/requests", method: "GET", body: nil, token: token)
        struct Wrapper: Codable { let requests: [String]; let names: [String: String]? }
        let w = try JSONDecoder().decode(Wrapper.self, from: data)
        return w.requests.map { FriendRequest(id: $0, name: w.names?[$0] ?? $0) }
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

    /// A month (YYYY-MM) of a user's prayers — yourself or a friend.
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

    private static let offlineCodes: Set<URLError.Code> =
        [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff]

    /// iOS would write every answer to a file of its own: logins, my email, what friends
    /// prayed. It would still be there after logging out, and with a phone whose clock was
    /// set back it would be shown instead of asking. So nothing is kept, and what earlier
    /// versions left is deleted. What the app needs without internet it saves itself.
    private static let keepsNoAnswers: Void = {
        URLCache.shared.removeAllCachedResponses()
        URLCache.shared.memoryCapacity = 0
        URLCache.shared.diskCapacity = 0
    }()

    @discardableResult
    private func send(_ path: String, method: String, body: [String: Any]?, token: String? = nil,
                      query: [URLQueryItem]? = nil) async throws -> Data {
        var url = baseURL.appendingPathComponent(path)
        if let query, var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.queryItems = query
            url = comps.url ?? url
        }
        Self.keepsNoAnswers
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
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
        } catch let error as URLError where Self.offlineCodes.contains(error.code) {
            throw APIError.offline
        } catch {
            throw APIError.unreachable
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.unreachable }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw APIError.server(detail ?? "Request failed (\(http.statusCode))", status: http.statusCode)
        }
        return data
    }
}
