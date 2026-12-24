//
//  AccountSetupViews.swift
//  salattracker
//
//  One-time screens shown over the app after logging in, when the account still
//  needs something:
//
//  • EmailSetupView: older (username-only) accounts add and verify an email and
//    choose a display name, so they can log in by email and reset passwords.
//  • DisplayNameSetupView: a verified account with no display name yet (a sign-up
//    that was left at the name step).
//
//  Both can be left by signing out, so nobody is ever stuck.
//

import SwiftUI

// MARK: - An older account adding its email

struct EmailSetupView: View {
    @ObservedObject var auth: AuthManager
    /// Their real streak, for the leaderboard preview.
    let streak: Int
    @StateObject private var flow: EmailSetupFlow
    @FocusState private var focus: AuthField?

    init(auth: AuthManager, streak: Int) {
        self.auth = auth
        self.streak = streak
        _flow = StateObject(wrappedValue: EmailSetupFlow(service: auth, resuming: PendingAuth.load()))
    }

    var body: some View {
        ZStack {
            AuthSky(dawn: AuthSky.dawn(step: flow.step.rawValue))
            Group {
                switch flow.step {
                case .email: emailStep
                case .code: codeStep
                case .name: nameStep
                }
            }
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.35), value: flow.step)
        .animation(.easeOut(duration: 0.2), value: flow.problem)
        .reports(flow.problem, $focus)
        .announcesPage(flow.step)
        .accessibilityAddTraits(.isModal)
    }

    private var emailStep: some View {
        AuthPage(step: 1, focus: $focus) {
            VStack(spacing: 0) {
                AuthTitle("Add your email",
                          "SmartSalat now uses email to log in instead of usernames. Your streak and friends stay just as they are.")
                AuthTextField(kind: .email, label: "Email", text: $flow.email, field: .email,
                              focus: $focus, problem: flow.problem, submitLabel: .send,
                              onSubmit: flow.sendCode)
                    .padding(.top, 28)
                if let problem = flow.problem, problem.place == .form {
                    AuthProblemText(problem: problem).padding(.top, 12)
                }
                AuthButton(title: "Send code", isWorking: flow.isWorking, action: flow.sendCode)
                    .padding(.top, 18)
            }
        } footer: {
            signOut
        }
        .opensKeyboard(for: .email, $focus)
    }

    private var codeStep: some View {
        AuthCodePage(email: flow.email, code: $flow.code, codeSentAt: flow.codeSentAt,
                     isWorking: flow.isWorking, problem: flow.problem, focus: $focus,
                     onVerify: flow.submitCode, onResend: flow.sendCode, onChangeEmail: flow.backToEmail)
    }

    private var nameStep: some View {
        AuthNamePage(title: "What should friends call you?",
                     detail: "This is how you'll show up in SalatStreaks.",
                     button: "Finish", name: $flow.name, photo: $flow.photo, savedPhoto: auth.avatarData,
                     streak: streak, isWorking: flow.isWorking, problem: flow.problem, focus: $focus,
                     onSubmit: flow.finish) { signOut }
    }

    private var signOut: some View {
        AuthLink("Sign out", font: .footnote) { auth.signOut() }
    }
}

// MARK: - Only the name is missing

struct DisplayNameSetupView: View {
    @ObservedObject var auth: AuthManager
    let streak: Int
    @StateObject private var flow: NameFlow
    @FocusState private var focus: AuthField?

    init(auth: AuthManager, streak: Int) {
        self.auth = auth
        self.streak = streak
        _flow = StateObject(wrappedValue: NameFlow(service: auth))
    }

    var body: some View {
        ZStack {
            AuthSky(dawn: AuthSky.dawn(step: 3))
            AuthNamePage(title: "What should friends call you?",
                         detail: "This is how you'll show up in SalatStreaks.",
                         button: "Start my streak", name: $flow.name, photo: $flow.photo,
                         savedPhoto: auth.avatarData, streak: streak, step: nil,
                         isWorking: flow.isWorking, problem: flow.problem, focus: $focus,
                         onSubmit: flow.submit) {
                AuthLink("Sign out", font: .footnote) { auth.signOut() }
            }
        }
        .animation(.easeOut(duration: 0.2), value: flow.problem)
        .reports(flow.problem, $focus)
        .accessibilityAddTraits(.isModal)
    }
}
