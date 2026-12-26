//
//  AvatarColors.swift
//  salattracker
//
//  The colour behind someone's first letter while they have no photo, the same in the app
//  and in the widgets.
//

import SwiftUI

enum AvatarColors {
    private static let palette: [(UInt, UInt)] = [
        (0x74A9D8, 0x3F6FA3), (0xE8AE7E, 0xB4703F), (0x8CC9A0, 0x4A8F66), (0xA993DC, 0x6A52A8),
        (0xDCBF63, 0xA08230), (0x72C2C0, 0x35817F), (0xE290A2, 0xAD5369), (0xB6A79A, 0x7A6A5C),
    ]

    /// Always the same for the same person.
    static func of(_ id: String) -> [Color] {
        let sum = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let pair = palette[sum % palette.count]
        return [Color(hex: pair.0), Color(hex: pair.1)]
    }
}
