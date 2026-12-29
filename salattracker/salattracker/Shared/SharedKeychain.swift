//
//  SharedKeychain.swift
//  salattracker
//
//  The signed-in auth token, stored in a Keychain item shared between the app
//  and the widget extension (via the App Group's Keychain access group) so the
//  widget's "tap to mark" intent can sync to the backend. Secrets never go in
//  UserDefaults or the repo.
//

import Foundation
import Security

enum SharedKeychain {
    private static let service = "com.smartsalat.auth"
    private static let tokenAccount = "authToken"
    private static let signupAccount = "pendingSignupToken"
    private static let appleUserAccount = "appleUserID"
    private static let appleNameAccount = "appleName"
    private static let logoutsAccount = "unsentLogouts"

    /// The auth token, or nil if signed out. Setting nil deletes the item.
    static var token: String? {
        get { read(tokenAccount) }
        set { set(newValue, tokenAccount) }
    }

    /// The new account's token while its owner is still choosing a name. Kept apart
    /// from `token`, so nobody counts as signed in before they have finished.
    static var pendingSignupToken: String? {
        get { read(signupAccount) }
        set { set(newValue, signupAccount) }
    }

    /// Apple's ID for the person who logged in with Apple on this phone. Nil for
    /// everyone who logged in another way.
    static var appleUserID: String? {
        get { read(appleUserAccount) }
        set { set(newValue, appleUserAccount) }
    }

    /// See `AppleName`.
    static var appleName: String? {
        get { read(appleNameAccount) }
        set { set(newValue, appleNameAccount) }
    }

    /// Logins that ended on this phone while the server couldn't be told. Until it knows,
    /// it counts this phone as logged in there.
    static var unsentLogouts: [String] {
        get { read(logoutsAccount)?.split(separator: "\n").map(String.init) ?? [] }
        set { set(newValue.joined(separator: "\n"), logoutsAccount) }
    }

    /// Store `token` and read it back; true only if it's really there.
    static func save(_ token: String) -> Bool {
        write(token, tokenAccount)
        return read(tokenAccount) == token
    }

    private static func set(_ value: String?, _ account: String) {
        if let value, !value.isEmpty { write(value, account) } else { delete(account) }
    }

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: AppGroup.keychainAccessGroup,
        ]
    }

    private static func read(_ account: String) -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func write(_ value: String, _ account: String) {
        let data = Data(value.utf8)
        let query = baseQuery(account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            // Readable by the widget after the first unlock, including while the
            // device is locked (needed for background timeline refreshes).
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert.merge(attributes) { _, new in new }
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    private static func delete(_ account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
    }
}
