//
//  AuthProblem.swift
//  salattracker
//
//  What went wrong on an account screen, in plain words, and which field it
//  belongs under. Kept apart from the screens so every message can be tested.
//

import Foundation

struct AuthProblem: Equatable {
    /// Where the message is shown. `.form` is just above the main button.
    enum Place { case email, password, newPassword, confirm, code, name, form }

    /// What can be done about it, beyond trying again.
    enum Remedy { case logIn, startOver }

    /// What was being asked of the server.
    enum Request { case logIn, apple, sendCode, checkCode, saveName, resetPassword, changePassword }

    let place: Place
    let message: String
    var remedy: Remedy?

    init(_ place: Place, _ message: String, remedy: Remedy? = nil) {
        self.place = place
        self.message = message
        self.remedy = remedy
    }

    init(_ error: Error, during request: Request) {
        if error is AppleIDFailure {
            self.init(.form, "Apple couldn't sign you in. Check that you're signed in to Apple in Settings, or use your email instead.")
            return
        }
        guard let error = error as? APIClient.APIError else {
            self.init(.form, "Something went wrong. Please try again.")
            return
        }
        switch error {
        case .offline:
            self.init(.form, "You're offline. Check your connection and try again.")
        case .unreachable:
            self.init(.form, "We couldn't reach SmartSalat. Please try again in a moment.")
        case .server(let detail, let status):
            self = Self.answer(status, detail.lowercased(), request)
                ?? AuthProblem(.form, status >= 500 ? "Something went wrong on our side. Please try again in a moment."
                                                    : detail)
        }
    }

    /// The server's answer in our words, or nil for one we don't know.
    private static func answer(_ status: Int, _ detail: String, _ request: Request) -> AuthProblem? {
        switch (request, status) {
        case (.logIn, 401):
            AuthProblem(.password, "That email and password don't match. Try again, or reset your password.")
        case (.logIn, 403):
            AuthProblem(.email, "This account logs in with its email now, not a username.")
        case (.logIn, 429):
            AuthProblem(.form, "Too many tries. Wait a minute, then try again.")

        case (.apple, 401):
            AuthProblem(.form, "Signing in with Apple didn't go through. Please try again.")
        case (.apple, 404):
            AuthProblem(.form, "Continue with Apple isn't available yet. Please use your email for now.")
        case (.apple, 409):
            AuthProblem(.form, "This email's account uses a different Apple ID. Log in with your email instead.")
        case (.apple, 429):
            AuthProblem(.form, "Too many tries. Wait a minute, then try again.")
        case (.apple, 503) where detail.contains("apple"):
            AuthProblem(.form, "We couldn't reach Apple. Please try again in a moment.")

        case (.sendCode, 409):
            AuthProblem(.email, "That email already has an account.", remedy: .logIn)
        case (.sendCode, 429):
            AuthProblem(.form, "Please wait a minute before asking for another code.")
        case (.sendCode, 502), (.sendCode, 503):
            AuthProblem(.form, "We couldn't send the email. Please try again in a moment.")
        case (.sendCode, 400) where detail.contains("start over"):
            AuthProblem(.form, "That code expired. Enter your password again and we'll send a new one.",
                        remedy: .startOver)
        case (.sendCode, 400) where detail.contains("password"):
            AuthProblem(.password, Password.rule)
        case (.sendCode, 400):
            badEmail

        case (.checkCode, 409):
            AuthProblem(.code, "That email already has an account.", remedy: .logIn)
        case (.resetPassword, 400) where detail.contains("password"):
            AuthProblem(.newPassword, Password.rule)
        case (.checkCode, 429), (.resetPassword, 429):
            AuthProblem(.code, detail.contains("new code")
                        ? "Too many tries with that code. Ask for a new one below."
                        : "Too many tries. Wait a minute, then try again.")
        case (.checkCode, 400), (.resetPassword, 400):
            AuthProblem(.code, detail.contains("incorrect")
                        ? "That's not the right code. Check the email and try again."
                        : "That code has expired. Ask for a new one below.")

        case (.changePassword, 401) where detail.contains("password"):
            AuthProblem(.password, "That's not your current password.")
        case (.changePassword, 400):
            AuthProblem(.newPassword, Password.rule)
        case (.saveName, 400):
            badName
        case (_, 401):
            AuthProblem(.form, "You've been signed out. Please log in again.", remedy: .logIn)
        default:
            nil
        }
    }

    // MARK: - Caught before asking the server

    static let noEmail = AuthProblem(.email, "Enter your email.")
    static let badEmail = AuthProblem(.email, "That doesn't look like an email address.")
    static let noPassword = AuthProblem(.password, "Enter your password.")
    static let shortCode = AuthProblem(.code, "Enter all 6 digits from the email.")
    static let badName = AuthProblem(.name, "Use 2–20 letters (A–Z), numbers or spaces.")
    static let mismatch = AuthProblem(.confirm, "The two passwords don't match.")

    static func email(_ raw: String) -> AuthProblem? {
        if EmailAddress.normalized(raw).isEmpty { return noEmail }
        return EmailAddress.isValid(raw) ? nil : badEmail
    }

    static func newPassword(_ raw: String, at place: Place) -> AuthProblem? {
        Password.isValid(raw) ? nil : AuthProblem(place, Password.rule)
    }
}
