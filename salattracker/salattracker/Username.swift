//
//  Username.swift
//  salattracker
//
//  The username rule, shared by sign-up and the change-username sheet. Mirrors
//  the backend: 3–20 characters, lowercase letters, numbers, underscore or
//  period. Input is lowercased first (as the server does), so typing uppercase
//  is accepted and folded to lowercase.
//

import Foundation

enum Username {
    /// Human-readable rule shown in the UI.
    static let rule = "3–20 characters: lowercase letters, numbers, _ or ."

    /// Trim and lowercase, matching the server's normalization.
    static func normalized(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Whether the normalized form satisfies the rule.
    static func isValid(_ raw: String) -> Bool {
        normalized(raw).range(of: "^[a-z0-9_.]{3,20}$", options: .regularExpression) != nil
    }
}
