//
//  AccountSetupViews.swift
//  salattracker
//
//  One-time, blocking setup screens shown over the app after sign-in:
//
//  • EmailSetupView — for older (username-only) accounts: add + verify an email
//    and pick a display name, so they can sign in by email and reset passwords.
//  • DisplayNameSetupView — a fallback for a verified account with no display
//    name yet (e.g. sign-up interrupted before the name step).
//
//  Both offer "Sign out" as an escape hatch so a user is never trapped.
//

import SwiftUI

// MARK: - Existing-user migration (email + display name)

struct EmailSetupView: View {
    @ObservedObject var auth: AuthManager

    private enum Step { case email, code, name }
    @State private var step: Step = .email

    @State private var email = ""
    @State private var code = ""
    @State private var displayName = ""

    @State private var working = false
    @State private var error: String?

    private var normalizedEmail: String { email.trimmingCharacters(in: .whitespaces).lowercased() }
    private var emailLooksValid: Bool {
        let e = normalizedEmail
        return e.contains("@") && e.contains(".") && !e.hasSuffix(".") && !e.hasPrefix("@")
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 40)
                    icon
                    switch step {
                    case .email: emailStep
                    case .code:  codeStep
                    case .name:  nameStep
                    }
                    signOutButton
                    Spacer(minLength: 24)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var icon: some View {
        ZStack {
            Circle().fill(Theme.primary.opacity(0.15)).frame(width: 100, height: 100)
            Image(systemName: step == .name ? "person.text.rectangle.fill" : "envelope.badge.fill")
                .font(.system(size: 38)).foregroundStyle(Theme.primary)
        }
    }

    // MARK: Steps

    private var emailStep: some View {
        VStack(spacing: 18) {
            titleBlock("SmartSalat now uses email to sign in",
                       "Add your email. From now on you'll use it to log in instead of your username.")
            AuthField(icon: "envelope.fill", placeholder: "Email", text: $email,
                      keyboard: .emailAddress, contentType: .emailAddress, submitLabel: .go,
                      onSubmit: sendCode)
            errorText
            AuthPrimaryButton(title: "Send Code", working: working,
                              enabled: emailLooksValid, action: sendCode)
        }
    }

    private func sendCode() {
        guard emailLooksValid else { return }
        run {
            try await auth.attachEmailStart(normalizedEmail)
            withAnimation(.easeInOut) { step = .code }
        }
    }

    private var codeStep: some View {
        VStack(spacing: 18) {
            titleBlock("Enter the Code",
                       "We sent a 6-digit code to \(normalizedEmail). It expires in 10 minutes.")
            CodeField(code: $code)
            errorText
            AuthPrimaryButton(title: "Verify", working: working,
                              enabled: code.count == 6, action: verify)
            ResendButton { await resend() }
            Button("Use a different email") { withAnimation(.easeInOut) { step = .email; code = "" } }
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(Theme.primary)
        }
    }

    private func verify() {
        run {
            try await auth.attachEmailVerify(code: code)
            withAnimation(.easeInOut) { step = .name }
        }
    }

    private func resend() async {
        error = nil
        do { try await auth.attachEmailStart(normalizedEmail) }
        catch { self.error = error.localizedDescription }
    }

    private var nameStep: some View {
        VStack(spacing: 18) {
            titleBlock("Choose a Display Name",
                       "This is what your friends will see. You can change it later in Settings.")
            AuthField(icon: "person.fill", placeholder: "Display name", text: $displayName,
                      autocapitalization: .words)
            Text(DisplayName.rule)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.subtle)
                .frame(maxWidth: .infinity, alignment: .leading)
            errorText
            AuthPrimaryButton(title: "Finish", working: working,
                              enabled: DisplayName.isValid(displayName), action: finish)
        }
    }

    private func finish() {
        run {
            try await auth.finishAccountSetup(email: normalizedEmail,
                                              displayName: DisplayName.normalized(displayName))
            // Setting email + display name clears the gate, dismissing this screen.
        }
    }

    // MARK: Helpers

    private var signOutButton: some View {
        Button("Sign Out") { auth.signOut() }
            .font(Theme.font(.subheadline, .semibold))
            .foregroundStyle(Theme.subtle)
            .padding(.top, 4)
    }

    private func titleBlock(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 10) {
            Text(title)
                .font(Theme.font(.largeTitle, .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(Theme.font(.body))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.subtle)
                .padding(.horizontal, 8)
        }
    }

    @ViewBuilder private var errorText: some View {
        if let error {
            Text(error).font(Theme.font(.footnote)).foregroundStyle(.red)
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

// MARK: - Display-name fallback

struct DisplayNameSetupView: View {
    @ObservedObject var auth: AuthManager

    @State private var displayName = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 40)
                    ZStack {
                        Circle().fill(Theme.primary.opacity(0.15)).frame(width: 100, height: 100)
                        Image(systemName: "person.text.rectangle.fill")
                            .font(.system(size: 38)).foregroundStyle(Theme.primary)
                    }
                    VStack(spacing: 10) {
                        Text("Choose a Display Name")
                            .font(Theme.font(.largeTitle, .bold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.text)
                        Text("This is what your friends will see. You can change it later in Settings.")
                            .font(Theme.font(.body))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.subtle)
                            .padding(.horizontal, 8)
                    }
                    AuthField(icon: "person.fill", placeholder: "Display name", text: $displayName,
                              autocapitalization: .words)
                    Text(DisplayName.rule)
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.subtle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let error {
                        Text(error).font(Theme.font(.footnote)).foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                    AuthPrimaryButton(title: "Continue", working: working,
                                      enabled: DisplayName.isValid(displayName), action: save)
                    Button("Sign Out") { auth.signOut() }
                        .font(Theme.font(.subheadline, .semibold))
                        .foregroundStyle(Theme.subtle)
                        .padding(.top, 4)
                    Spacer(minLength: 24)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func save() {
        working = true
        error = nil
        Task {
            do { try await auth.updateDisplayName(DisplayName.normalized(displayName)) }
            catch { self.error = error.localizedDescription }
            working = false
        }
    }
}
