//
//  PrivacyPolicy.swift
//  salattracker
//
//  The in-app privacy policy content. The hosted copy (served at /privacy by the
//  backend, which App Store Connect requires as a public URL) must say the same,
//  word for word; backend/tests/test_privacy.py checks that.
//

import Foundation

enum PrivacyPolicy {
    /// Bump this when the policy materially changes to force users to re-accept.
    /// From 3 on, friends may see which prayers were marked on past days: the server
    /// sends them only for people who accepted that (PAST_DAYS_POLICY in app.py).
    static let currentVersion = 3
    static let effectiveDate = "January 1, 2027"

    /// Written in the policy, where it can be tapped.
    static let email = "support@smartsalat.app"

    /// Where this phone keeps the version that was accepted.
    static let acceptedKey = "acceptedPrivacyVersion"

    static let sections: [(title: String, body: String)] = [
        ("Overview",
         """
         SmartSalat ("the App", "we", "us") helps you track your daily prayers, see \
         prayer times, find the Qibla and share prayer streaks with friends. This \
         policy explains what we collect, why, who handles it and what you can do \
         about it. By creating an account or using the App, you agree to it. The \
         App is operated by Roya Qaemi.
         """),

        ("Information You Give Us",
         """
         • Email address: used to log you in, to check that the address is yours \
         and to reset your password. If you use Continue with Apple, we get the \
         address Apple shares with us. That can be a private Hide My Email address, \
         or none at all.
         • Password: only if you sign up with email or set one later. We store a \
         secure hash of it (bcrypt), never the password itself.
         • Continue with Apple: we get a user ID that Apple creates for us, your \
         email address as described above and, the first time, your name. The name \
         fills in your display name on your device, and you can change it before it \
         is sent to us. We also keep a token from Apple for one purpose: to end the \
         link between your Apple ID and SmartSalat when you delete your account. We \
         never see your Apple ID password.
         • Display name and photo: the name your friends see, and a profile photo \
         if you add one. The App only gets the photo you pick, not your photo \
         library, and we store a small copy of it. Older accounts also have a \
         username.
         • Prayer activity: the prayers you mark as done (Fard, Sunnah and Witr), \
         their dates, and the streaks worked out from them. This can reveal your \
         religion, so we use it only to run the App.
         • Friends: your friend code, your friends and friend requests, the nudges \
         you send and your "What friends see" choice.
         • Reports: if you report a friend's photo, we store who reported whom and \
         when, so we can look into it.
         """),

        ("Information Collected Automatically",
         """
         • Location: if you allow it, your location is used on your device to \
         calculate prayer times and the Qibla direction. It is saved on your device \
         and never sent to our servers. To show the name of your city, or when you \
         search for a city, your iPhone asks Apple's map service, which receives that \
         location or the text you typed. You can pick a city yourself or say no to \
         location; times may then be approximate.
         • Time zone: your phone's time difference from UTC, so that "today" is \
         right for you and your friends. The App sends it when you sign up or log \
         in, and updates it when you open the App.
         • Notifications: prayer reminders and the streak reminder are scheduled on \
         your device. If you allow notifications, we also store a device token from \
         Apple so that your friends' nudges can reach you.
         • Login session: a random token keeps you logged in. It is kept in your \
         device's Keychain and stops working after 180 days.
         • Privacy policy: which version of this policy you accepted.
         • Dates: when you created your account and when your prayers were last \
         saved.
         • Technical data: our server uses your IP address for a short time to \
         limit repeated attempts, and our hosting provider may process it whenever \
         the App connects, as with any online service.
         """),

        ("How We Use Your Information",
         """
         We use this information only to run the App: to log you in, keep your \
         prayers and streaks in sync, calculate prayer times and the Qibla \
         direction, send you codes, reminders and nudges, show your friends what \
         you share with them, and keep accounts safe.
         """),

        ("Who Can See It",
         """
         • Friends: people you are friends with see your display name, photo, streak \
         and rank. If "What friends see" is set to Full, they also see which of the \
         five daily prayers you marked, today and on past days, and they can nudge \
         you. With Streak only, they see none of that. A new account shares only the \
         streak until you choose. An older account that never chose counts as Full. \
         Your name is shown when you send a friend request or a nudge. Your \
         email address is never shown to other users.
         • Widgets: anyone who can see your screen can see the widgets you add to \
         your Home Screen or Lock Screen, for example your streak and today's \
         prayers. The SalatStreaks widget also shows what your friends share with \
         you, and your friends' widgets can show what you share with them.
         • Render: hosts our server.
         • MongoDB Atlas: stores our database, with your account, prayer activity \
         and friends.
         • Resend: sends our emails. It receives your email address and the code we \
         send you.
         • Apple: provides Continue with Apple, delivers nudges and looks up \
         places, as described above.
         • These companies handle data to provide their service to us, and may do \
         so in the United States or other countries.
         • When you share a picture of your streak or your friend code, it goes \
         only where you send it.
         • We may disclose information if the law requires it.
         """),

        ("Storage & Security",
         """
         Your account and prayer data are stored in our database. Your location, your \
         settings, a copy of your profile, a copy of your prayer records and a copy \
         of what your friends share with you are stored on your device, where the App \
         and its widgets use them. If you back up your iPhone, for example to iCloud, \
         these copies can be in the backup. Data travels over encrypted connections \
         (HTTPS), passwords are hashed, and login tokens are kept in the Keychain. No \
         system is 100% secure, but we take reasonable measures to protect your \
         information.
         """),

        ("Your Choices & Data Deletion",
         """
         • Delete your account at any time in the App: open Settings and tap Delete \
         Account. This immediately and permanently removes your account, email \
         address, name, photo, prayer records, friend connections, device token and \
         login sessions from our database. If you use Continue with Apple, we also \
         ask Apple to end the link.
         • A few things go a little later: nudges are deleted after about 2 days, \
         emailed codes after about 10 minutes, and a username you gave up can stay \
         reserved for 30 days. Reports are kept for as long as we need them to deal \
         with the problem.
         • The copies on your device are removed when you delete the App.
         • Change your name, photo and what friends see at any time in the App's \
         Settings.
         • Turn location and notifications on or off in iPhone Settings. You can \
         also stop using your Apple ID with SmartSalat there. That signs you out \
         but does not delete your account.
         • To ask for a copy of your data, a correction or deletion, email us at \
         support@smartsalat.app.
         """),

        ("Children's Privacy",
         """
         The App is not directed to children under 13, and we do not knowingly \
         collect personal information from children under 13. If you believe a \
         child has given us information, please contact us and we will delete it.
         """),

        ("Changes to This Policy",
         """
         We may update this policy from time to time. The date at the top shows the \
         latest version. If something important changes, the App asks you to accept \
         the new version before you go on.
         """),

        ("Contact",
         """
         If you have questions about this policy or your data, email us at \
         support@smartsalat.app.
         """),
    ]
}

// MARK: - Showing it

extension PrivacyPolicy {
    /// One bullet, or a text without one. `lead` and `rest` together are its exact words.
    struct Paragraph: Equatable {
        let isBullet: Bool
        /// What it's about, in bold: the words before the colon, as on the website.
        let lead: String
        let rest: String
    }

    /// Two bullets that are about something, too, but have no colon.
    private static let otherLeads = ["Delete your account", "Change your name, photo and what friends see"]

    static func paragraphs(of body: String) -> [Paragraph] {
        body.split(separator: "\n").map { line in
            guard line.hasPrefix("• ") else { return Paragraph(isBullet: false, lead: "", rest: String(line)) }
            let text = line.dropFirst(2)
            var lead = otherLeads.first(where: text.hasPrefix) ?? ""
            if lead.isEmpty, let colon = text.range(of: ": "),
               text.distance(from: text.startIndex, to: colon.lowerBound) <= 30 {
                lead = text[..<colon.lowerBound] + ":"
            }
            return Paragraph(isBullet: true, lead: lead, rest: String(text.dropFirst(lead.count)))
        }
    }
}
