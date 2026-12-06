//
//  LoginView.swift
//  salattracker
//
//  The signed-out root. Signs in with email + password, links to "Forgot
//  password?" and to creating an account. Users never see or type a username;
//  a small link routes older (username-only) accounts through a one-time
//  username login that leads straight into adding an email.
//

import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var auth: AuthManager

    private enum Screen { case login, signup, forgot, usernameLogin }
    @State private var screen: Screen = .login

    @State private var email = ""
    @State private var password = ""

    private var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            switch screen {
            case .login:
                loginContent
            case .signup:
                SignUpView(onCancel: { go(.login) })
            case .forgot:
                ForgotPasswordView(onDone: { go(.login) })
            case .usernameLogin:
                UsernameLoginView(onCancel: { go(.login) })
            }
        }
        .animation(.easeInOut, value: screen)
    }

    private func go(_ next: Screen) {
        auth.errorMessage = nil
        screen = next
    }

    private var loginContent: some View {
        VStack(spacing: 22) {
            Spacer()

            VStack(spacing: 10) {
                Text("🕌").font(.system(size: 60))
                Text("SmartSalat")
                    .font(Theme.font(.largeTitle, .bold))
                    .foregroundStyle(Theme.text)
                Text("Welcome back")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.subtle)
            }

            VStack(spacing: 12) {
                AuthField(icon: "envelope.fill", placeholder: "Email",
                          text: $email, keyboard: .emailAddress,
                          contentType: .emailAddress, submitLabel: .next)
                AuthField(icon: "lock.fill", placeholder: "Password",
                          text: $password, secure: true, contentType: .password,
                          submitLabel: .go, onSubmit: submit)
            }

            Button { go(.forgot) } label: {
                Text("Forgot password?")
                    .font(Theme.font(.subheadline, .semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            if let error = auth.errorMessage {
                Text(error)
                    .font(Theme.font(.footnote))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            AuthPrimaryButton(title: "Log In", working: auth.isWorking,
                              enabled: canSubmit, action: submit)

            Button { go(.signup) } label: {
                Text("New here? Create an account")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.primary)
            }

            Button { go(.usernameLogin) } label: {
                Text("Had an account with a username?")
                    .font(Theme.font(.footnote))
                    .foregroundStyle(Theme.subtle)
            }
            .padding(.top, 2)

            Spacer()
            Spacer()
        }
        .padding(28)
    }

    private func submit() {
        guard canSubmit else { return }
        Task { await auth.signIn(identifier: email.trimmingCharacters(in: .whitespaces),
                                 password: password) }
    }
}

/// One-time sign-in for older accounts that still use a username. On success the
/// user is signed in with no verified email yet, so the app immediately shows
/// the add-email + display-name setup screen (which can't be skipped).
private struct UsernameLoginView: View {
    @EnvironmentObject private var auth: AuthManager
    let onCancel: () -> Void

    @State private var username = ""
    @State private var password = ""

    private var canSubmit: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack {
                    Button(action: onCancel) {
                        Image(systemName: "chevron.left")
                            .font(.headline)
                            .foregroundStyle(Theme.subtle)
                            .frame(width: 40, height: 40)
                            .background(Theme.surface, in: Circle())
                    }
                    Spacer()
                }

                VStack(spacing: 10) {
                    Text("Sign in with your username")
                        .font(Theme.font(.title, .bold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.text)
                    Text("Use your old username and password this one time. Next you'll add an email, and you'll use that to sign in from now on.")
                        .font(Theme.font(.subheadline))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.subtle)
                }
                .padding(.top, 8)

                VStack(spacing: 12) {
                    AuthField(icon: "person.fill", placeholder: "Username",
                              text: $username, submitLabel: .next)
                    AuthField(icon: "lock.fill", placeholder: "Password",
                              text: $password, secure: true, contentType: .password,
                              submitLabel: .go, onSubmit: submit)
                }

                if let error = auth.errorMessage {
                    Text(error)
                        .font(Theme.font(.footnote))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                AuthPrimaryButton(title: "Continue", working: auth.isWorking,
                                  enabled: canSubmit, action: submit)

                Spacer(minLength: 24)
            }
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    private func submit() {
        guard canSubmit else { return }
        Task { await auth.signIn(identifier: username.trimmingCharacters(in: .whitespaces),
                                 password: password) }
    }
}
