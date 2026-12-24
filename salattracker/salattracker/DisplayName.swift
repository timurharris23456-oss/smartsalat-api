//
//  DisplayName.swift
//  salattracker
//
//  The display-name, password and email rules, shared by sign-up, the account-setup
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

    /// The name from someone's Apple ID, made to fit the rule: "Zoë O'Brien-Lee"
    /// becomes "Zoe OBrien Lee". Nil if nothing sensible is left, and then they
    /// simply type one.
    static func suggestion(from name: PersonNameComponents) -> String? {
        let given = fitted(name.givenName ?? ""), family = fitted(name.familyName ?? "")
        let full = normalized(given + " " + family)
        return [full, given, normalized(String(given.prefix(20)))].first { isValid($0) }
    }

    private static func fitted(_ raw: String) -> String {
        // Arabic letters written in Latin ones lose their vowels ("mhmd"), which is
        // no way to write someone's name.
        guard raw.range(of: #"[\p{Arabic}\p{Hebrew}]"#, options: .regularExpression) == nil else { return "" }
        let latin = raw.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) ?? raw
        let allowed = latin.compactMap { letter -> Character? in
            if letter.isASCII, letter.isLetter || letter.isNumber { return letter }
            return letter.isWhitespace || "-‐–._".contains(letter) ? " " : nil
        }
        return normalized(String(allowed))
    }
}

enum EmailAddress {
    static func normalized(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The server's own check: something@something.something, with no spaces.
    static func isValid(_ raw: String) -> Bool {
        normalized(raw).range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
    }
}

enum Password {
    /// Minimum length for new sign-ups and password changes (old passwords are
    /// grandfathered in at login).
    static let minLength = 8
    static let rule = "At least \(minLength) characters."
    static func isValid(_ raw: String) -> Bool { raw.count >= minLength }
}

/// The 6-digit code from an email, however it arrives: typed, pasted or autofilled.
enum OneTimeCode {
    static let length = 6

    /// What the boxes hold after `raw` replaced `current`. A whole code pasted onto
    /// a half-typed one wins, and Arabic or Persian digits count as digits.
    static func digits(in raw: String, over current: String) -> String {
        let all = digits(raw)
        if all.count > length, all.hasPrefix(current) {
            let added = all.dropFirst(current.count)
            if added.count >= length || current.count == length { return String(added.prefix(length)) }
        }
        return String(all.prefix(length))
    }

    private static func digits(_ raw: String) -> String {
        raw.compactMap { $0.wholeNumberValue }.filter { 0...9 ~= $0 }.map(String.init).joined()
    }
}
