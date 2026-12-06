//
//  DisplayName.swift
//  salattracker
//
//  The display-name and password rules, shared by sign-up, the account-setup
//  screens, and Settings. Mirrors the backend: display names are 2–20
//  characters (letters, numbers and spaces, not unique); passwords are at
//  least 8 characters for new sign-ups and password changes.
//

import Foundation

enum DisplayName {
    /// Human-readable rule shown in the UI.
    static let rule = "2–20 characters: letters, numbers and spaces."

    /// Trim the ends and collapse inner runs of whitespace to a single space —
    /// matching the server's `" ".join(name.split())`.
    static func normalized(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Whether the normalized form satisfies the rule.
    static func isValid(_ raw: String) -> Bool {
        normalized(raw).range(of: "^[A-Za-z0-9 ]{2,20}$", options: .regularExpression) != nil
    }
}

enum Password {
    /// Minimum length for new sign-ups and password changes (old passwords are
    /// grandfathered in at login).
    static let minLength = 8
    static let rule = "At least \(minLength) characters."
    static func isValid(_ raw: String) -> Bool { raw.count >= minLength }
}
