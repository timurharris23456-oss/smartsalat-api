//
//  ForgotPasswordView.swift
//  salattracker
//
//  Reset a forgotten password: enter the account email, receive a 6-digit code,
//  then set a new password. The server always reports the code as sent (so it
//  can't be used to probe which emails exist).
//

import SwiftUI

struct ForgotPasswordView: View {
    @EnvironmentObject private var auth: AuthManager
    /// Called to return to the login screen (on cancel or after a reset).
    let onDone: () -> Void

    private enum Step { case email, reset }
    @State private var step: Step = .email

    @State private var email = ""
    @State private var code = ""
    @State private var newPassword = ""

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
                case .email: emailStep
                case .reset: resetStep
                }
                Spacer(minLength: 24)
            }
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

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
        case .email: onDone()
        case .reset: withAnimation(.easeInOut) { step = .email }
        }
    }

    // MARK: - Step 1: email

    private var emailStep: some View {
        VStack(spacing: 18) {
            titleBlock("Reset your password",
                       "Enter your account email and we'll send you a reset code.")

            AuthField(icon: "envelope.fill", placeholder: "Email", text: $email,
                      keyboard: .emailAddress, contentType: .emailAddress, submitLabel: .go,
                      onSubmit: sendCode)
            errorText

            AuthPrimaryButton(title: "Send Reset Code", working: working,
                              enabled: emailLooksValid, action: sendCode)
        }
    }

    private func sendCode() {
        guard emailLooksValid else { return }
        run {
            try await auth.forgotPassword(email: normalizedEmail)
            withAnimation(.easeInOut) { step = .reset }
        }
    }

    // MARK: - Step 2: code + new password

    private var resetStep: some View {
        VStack(spacing: 18) {
            titleBlock("Enter the code",
                       "If an account exists for \(normalizedEmail), a 6-digit code is on its way.")

            CodeField(code: $code)
            AuthField(icon: "lock.fill", placeholder: "New password", text: $newPassword,
                      secure: true, contentType: .newPassword)
            Text(Password.rule)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.subtle)
                .frame(maxWidth: .infinity, alignment: .leading)

            errorText

            AuthPrimaryButton(title: "Reset Password", working: working,
                              enabled: code.count == 6 && Password.isValid(newPassword),
                              action: reset)

            ResendButton { await resend() }
        }
    }

    private func reset() {
        run {
            try await auth.resetPassword(email: normalizedEmail, code: code, newPassword: newPassword)
            onDone()   // back to login; they sign in with the new password
        }
    }

    private func resend() async {
        error = nil
        do { try await auth.resendCode(email: normalizedEmail, purpose: "reset") }
        catch { self.error = error.localizedDescription }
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
