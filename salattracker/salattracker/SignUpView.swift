//
//  SignUpView.swift
//  salattracker
//
//  Create an account with email + password. We email a 6-digit code, verify it
//  (which creates the account and issues a session), then collect a display
//  name before committing the sign-in — so the user lands in onboarding with a
//  name already set.
//

import SwiftUI

struct SignUpView: View {
    @EnvironmentObject private var auth: AuthManager
    let onCancel: () -> Void

    private enum Step { case credentials, verify, name }
    @State private var step: Step = .credentials

    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var displayName = ""

    // The not-yet-committed session from a verified sign-up code.
    @State private var token: String?
    @State private var username: String?
    @State private var friendCode: String?
    @State private var verifiedEmail: String?

    @State private var working = false
    @State private var error: String?

    private var normalizedEmail: String { email.trimmingCharacters(in: .whitespaces).lowercased() }
    private var emailLooksValid: Bool {
        let e = normalizedEmail
        return e.contains("@") && e.contains(".") && !e.hasSuffix(".") && !e.hasPrefix("@")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                switch step {
                case .credentials: credentialsStep
                case .verify:      verifyStep
                case .name:        nameStep
                }
                Spacer(minLength: 24)
            }
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .foregroundStyle(Theme.subtle)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
            }
            Spacer()
        }
    }

    private func back() {
        error = nil
        switch step {
        case .credentials: onCancel()
        case .verify: withAnimation(.easeInOut) { step = .credentials }
        case .name: break   // the account exists now; the only way out is to finish
        }
    }

    // MARK: - Step 1: email + password

    private var credentialsStep: some View {
        VStack(spacing: 18) {
            titleBlock("Create your account",
                       "You'll use your email to sign in and to reset your password.")

            VStack(spacing: 12) {
                AuthField(icon: "envelope.fill", placeholder: "Email", text: $email,
                          keyboard: .emailAddress, contentType: .emailAddress, submitLabel: .next)
                AuthField(icon: "lock.fill", placeholder: "Password", text: $password,
                          secure: true, contentType: .newPassword)
            }

            Text(Password.rule)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.subtle)
                .frame(maxWidth: .infinity, alignment: .leading)

            errorText

            AuthPrimaryButton(title: "Continue", working: working,
                              enabled: emailLooksValid && Password.isValid(password),
                              action: startSignup)
        }
    }

    private func startSignup() {
        run {
            try await auth.signupStart(email: normalizedEmail, password: password)
            withAnimation(.easeInOut) { step = .verify }
        }
    }

    // MARK: - Step 2: verify code

    private var verifyStep: some View {
        VStack(spacing: 18) {
            titleBlock("Enter the code",
                       "We sent a 6-digit code to \(normalizedEmail). It expires in 10 minutes.")

            CodeField(code: $code)
            errorText

            AuthPrimaryButton(title: "Verify", working: working,
                              enabled: code.count == 6, action: verify)

            ResendButton { await resend() }
        }
    }

    private func verify() {
        run {
            let session = try await auth.signupVerify(email: normalizedEmail, code: code)
            token = session.token
            username = session.username
            friendCode = session.friendCode
            verifiedEmail = session.email ?? normalizedEmail
            code = ""
            withAnimation(.easeInOut) { step = .name }
        }
    }

    private func resend() async {
        error = nil
        do { try await auth.resendCode(email: normalizedEmail, purpose: "signup") }
        catch { self.error = error.localizedDescription }
    }

    // MARK: - Step 3: display name

    private var nameStep: some View {
        VStack(spacing: 18) {
            titleBlock("Choose a display name",
                       "This is what your friends will see. You can change it later.")

            AuthField(icon: "person.fill", placeholder: "Display name", text: $displayName,
                      autocapitalization: .words)
            Text(DisplayName.rule)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.subtle)
                .frame(maxWidth: .infinity, alignment: .leading)

            errorText

            AuthPrimaryButton(title: "Continue", working: working,
                              enabled: DisplayName.isValid(displayName), action: finish)
        }
    }

    private func finish() {
        guard let token, let username else { return }
        run {
            try await auth.completeSignup(token: token, username: username,
                                          friendCode: friendCode, email: verifiedEmail,
                                          displayName: DisplayName.normalized(displayName))
            // Committing signs the user in; RootView swaps to the app + onboarding.
        }
    }

    // MARK: - Helpers

    private func titleBlock(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 10) {
            Text(title)
                .font(Theme.font(.title, .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(Theme.font(.subheadline))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.subtle)
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var errorText: some View {
        if let error {
            Text(error)
                .font(Theme.font(.footnote))
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        error = nil
        Task {
            do { try await action() }
            catch { self.error = error.localizedDescription }
            working = false
        }
    }
}
