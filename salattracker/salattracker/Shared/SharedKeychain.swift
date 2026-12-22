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
    private static let account = "authToken"

    /// The auth token, or nil if signed out. Setting nil deletes the item.
    static var token: String? {
        get { read() }
        set {
            if let newValue, !newValue.isEmpty { write(newValue) } else { delete() }
        }
    }

    /// Store `token` and read it back; true only if it's really there.
    static func save(_ token: String) -> Bool {
        write(token)
        return read() == token
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: AppGroup.keychainAccessGroup,
        ]
    }

    private static func read() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func write(_ value: String) {
        let data = Data(value.utf8)
        let query = baseQuery()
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

    private static func delete() {
        SecItemDelete(baseQuery() as CFDictionary)
    }
}
