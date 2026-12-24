//
//  AccountSheets.swift
//  salattracker
//
//  The account sheets opened from Settings, in the same style as the login screens:
//  change name, change password and delete account.
//

import SwiftUI

/// Change the display name other users see.
struct ChangeNameSheet: View {
    @ObservedObject var auth: AuthManager
    let streak: Int
    @StateObject private var flow: NameFlow
    @FocusState private var focus: AuthField?
    @Environment(\.dismiss) private var dismiss

    init(auth: AuthManager, streak: Int) {
        self.auth = auth
        self.streak = streak
        _flow = StateObject(wrappedValue: NameFlow(service: auth, name: auth.displayName ?? ""))
    }

    var body: some View {
        ZStack {
            AuthSky(isSheet: true)
            AuthNamePage(title: "Change your name", detail: "This is how you show up in SalatStreaks.",
                         button: "Save", name: $flow.name, photo: $flow.photo, savedPhoto: auth.avatarData,
                         photoNote: "Tap the photo to change it.", streak: streak, step: nil, isWorking: flow.isWorking, problem: flow.problem,
                         focus: $focus, back: ("Cancel", { flow.cancel(); dismiss() }),
                         onSubmit: flow.submit) { EmptyView() }
                .padding(.top, 10)
        }
        .animation(.easeOut(duration: 0.2), value: flow.problem)
        .onChange(of: flow.isDone) { _, isDone in if isDone { dismiss() } }
        .reports(flow.problem, $focus)
    }
}

/// Change the account password: the current one, then the new one twice.
struct ChangePasswordSheet: View {
    @StateObject private var flow: ChangePasswordFlow
    @FocusState private var focus: AuthField?
    @Environment(\.dismiss) private var dismiss

    private let email: String

    init(auth: AuthManager) {
        _flow = StateObject(wrappedValue: ChangePasswordFlow(service: auth))
        email = auth.email ?? ""
    }

    var body: some View {
        ZStack {
            AuthSky(isSheet: true)
            AuthPage(back: ("Cancel", { flow.abandon { dismiss() } }), focus: $focus) {
                VStack(spacing: 0) {
                    AuthTitle("Change password", "You'll use the new one the next time you log in.")
                    AuthTextField(kind: .password, label: "Current password", text: $flow.current,
                                  field: .password, focus: $focus, problem: flow.problem) {
                        focus = .newPassword
                    }
                    .padding(.top, 28)
                    AuthTextField(kind: .newPassword, label: "New password", text: $flow.new,
                                  field: .newPassword, focus: $focus, problem: flow.problem,
                                  saysProblem: false) { focus = .confirm }
                        .background { PasswordOwner(email: email) }
                        .padding(.top, 24)
                    AuthRule(text: "At least \(Password.minLength) characters",
                             isMet: Password.isValid(flow.new), isWrong: flow.problem?.place == .newPassword)
                        .padding(.vertical, 12)
                    AuthTextField(kind: .newPassword, label: "Type it again", text: $flow.confirm,
                                  field: .confirm, focus: $focus, problem: flow.problem,
                                  submitLabel: .go, onSubmit: flow.submit)
                    if let problem = flow.problem, problem.place == .form {
                        AuthProblemText(problem: problem).padding(.top, 12)
                    }
                    AuthButton(title: "Change password", isWorking: flow.isWorking, action: flow.submit)
                        .padding(.top, 20)
                }
            } footer: {
                EmptyView()
            }
            .padding(.top, 10)
        }
        .animation(.easeOut(duration: 0.2), value: flow.problem)
        // A swipe would leave the boxes full, and iOS would offer to save them.
        .interactiveDismissDisabled(flow.hasPassword)
        .onChange(of: flow.isDone) { _, isDone in if isDone { dismiss() } }
        .reports(flow.problem, $focus)
    }
}

/// Account-deletion confirmation. The user must type "DELETE" before the button
/// works, guarding against accidental deletion. An account made with Apple is then
/// confirmed on Apple's own sheet.
struct DeleteAccountSheet: View {
    @ObservedObject var auth: AuthManager
    @FocusState private var focus: AuthField?
    @Environment(\.dismiss) private var dismiss
    @State private var confirmation = ""

    /// The exact word the user must type to enable deletion.
    private let phrase = "DELETE"
    private var canDelete: Bool {
        confirmation.trimmingCharacters(in: .whitespaces) == phrase
    }

    var body: some View {
        ZStack {
            AuthSky(isSheet: true)
            AuthPage(back: ("Cancel", { dismiss() }), isWorking: auth.isWorking, focus: $focus) {
                VStack(spacing: 0) {
                    AuthTitle("Delete account",
                              Text("This can't be undone. ").fontWeight(.semibold)
                                  .foregroundStyle(AuthTone.error)
                                  + Text("It permanently removes your prayer history, streaks, and friends from our servers."))
                    Text("Type \(phrase) to confirm")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AuthTone.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .padding(.top, 28)
                    AuthTextField(kind: .confirmWord, label: phrase, text: $confirmation, field: .confirm,
                                  focus: $focus, problem: nil, submitLabel: .done) { focus = nil }
                        .padding(.top, 10)
                    if let error = auth.errorMessage {
                        AuthProblemText(problem: AuthProblem(.form, error)).padding(.top, 12)
                    }
                    AuthButton(title: "Delete my account", isWorking: auth.isWorking, isDestructive: true) {
                        Task {
                            await auth.deleteAccount()
                            // On success the user is signed out and this screen is
                            // torn down anyway; if we're still signed in the delete
                            // failed, so keep the sheet open to show the error.
                            if !auth.isSignedIn { dismiss() }
                        }
                    }
                    .disabled(!canDelete)
                    .opacity(canDelete ? 1 : 0.45)
                    .padding(.top, 20)
                    if auth.isAppleOnly {
                        Text("Apple will ask you to confirm it's you.")
                            .font(.footnote)
                            .foregroundStyle(AuthTone.subtle)
                            .multilineTextAlignment(.center)
                            .padding(.top, 14)
                    }
                }
            } footer: {
                EmptyView()
            }
            .padding(.top, 10)
        }
        .interactiveDismissDisabled(auth.isWorking)
        .onAppear { auth.errorMessage = nil }
    }
}
