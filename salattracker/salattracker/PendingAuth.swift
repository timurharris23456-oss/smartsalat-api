//
//  PendingAuth.swift
//  salattracker
//
//  Where someone was in an account flow that waits for an emailed code. Reading
//  the email means leaving the app, and iOS may close it meanwhile; this brings
//  them back to the same step. Never holds a password, and the new account's
//  token goes in the Keychain, not here.
//

import Foundation

struct PendingAuth: Codable, Equatable {
    enum Step: String, Codable {
        case signupCode, signupName
        case resetCode
        /// An older account adding its email (already signed in).
        case setupCode
    }

    var step: Step
    var email: String
    /// When the last code was sent, for the "Resend in" countdown.
    var codeSentAt: Date
    // The new account, once its code has been accepted.
    var username: String?
    var friendCode: String?
    // An account made with Apple, and the name Apple gave for it.
    var usesApple: Bool?
    var name: String?

    static let key = "pendingAuth"
    /// A code lasts 10 minutes. After an hour it's a fresh visit, not a return.
    static let codeStepLasts: TimeInterval = 60 * 60

    func isWorthResuming(at now: Date) -> Bool {
        step == .signupName || abs(now.timeIntervalSince(codeSentAt)) < Self.codeStepLasts
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    static func load(from defaults: UserDefaults = .standard, now: Date = Date()) -> PendingAuth? {
        guard let data = defaults.data(forKey: key) else { return nil }
        guard let pending = try? JSONDecoder().decode(PendingAuth.self, from: data),
              pending.isWorthResuming(at: now) else {
            defaults.removeObject(forKey: key)
            return nil
        }
        return pending
    }

    /// Finished, given up, or signed in or out: nothing to come back to.
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        SharedKeychain.pendingSignupToken = nil
    }
}
