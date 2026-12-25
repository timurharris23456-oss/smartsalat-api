//
//  LoginView.swift
//  salattracker
//
//  Everything someone sees while logged out: a welcome screen, log in, sign up and
//  forgot password, all in front of one dawn sky that stays put while they change.
//  Users never see a username; "Need help?" is there for the few older accounts
//  that never added an email.
//

import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var auth: AuthManager
    @AppStorage(PrivacyPolicy.acceptedKey) private var acceptedPrivacyVersion = 0

    private enum Screen: Equatable { case welcome, logIn, signUp, forgot }
    @State private var screen: Screen
    /// Carried from one screen to the next, so it's only typed once.
    @State private var email = ""
    @State private var passwordWasReset = false
    /// Which sign-up step is showing, for the sky.
    @State private var signUpStep = 1
    /// A sign-up or reset to pick up again, from before the app was closed.
    @State private var pending: PendingAuth?

    init() {
        let pending = PendingAuth.load()
        _pending = State(initialValue: pending)
        let screen: Screen = switch pending?.step {
        case .signupCode, .signupName: .signUp
        case .resetCode: .forgot
        case .setupCode, nil: .welcome
        }
        _screen = State(initialValue: screen)
    }

    var body: some View {
        ZStack {
            AuthSky(dawn: dawn, isOpen: screen == .welcome)

            Group {
                switch screen {
                case .welcome:
                    WelcomePage(service: auth, apple: auth.apple, appleWasStopped: auth.appleWasStopped,
                                onContinue: agree, onNewAccount: nameStep,
                                onSignUp: { go(.signUp) }, onLogIn: { go(.logIn) })
                case .logIn:
                    LogInPage(service: auth, apple: auth.apple, email: $email,
                              passwordWasReset: passwordWasReset, onNewAccount: nameStep,
                              onForgot: { go(.forgot) }, onSignUp: { go(.signUp) })
                case .signUp:
                    SignUpView(service: auth, email: $email, step: $signUpStep, resuming: pending,
                               onLogIn: { go(.logIn) }, onBack: { go(.welcome) })
                case .forgot:
                    ForgotPasswordView(service: auth, email: $email, resuming: pending,
                                       onBack: { go(.logIn) },
                                       onReset: { passwordWasReset = true; go(.logIn) })
                }
            }
            .transition(.opacity)
        }
        .announcesPage(screen)
    }

    /// The sign-up brings the dawn up a little with each step.
    private var dawn: CGFloat {
        switch screen {
        case .welcome: 0.22
        case .logIn: 0.78
        case .forgot: 0.84
        case .signUp: AuthSky.dawn(step: signUpStep)
        }
    }

    private func go(_ next: Screen, resuming step: PendingAuth? = nil) {
        pending = step   // before the page opens: it reads this once
        if next != .logIn { passwordWasReset = false }
        if next != .signUp { signUpStep = 1 }
        withAnimation(.easeInOut(duration: 0.35)) { screen = next }
    }

    /// Someone new came in with Apple: only their name and photo are left.
    private func nameStep(_ account: PendingAuth) { go(.signUp, resuming: account) }

    /// "By continuing you agree to our Privacy Policy."
    private func agree() { acceptedPrivacyVersion = PrivacyPolicy.currentVersion }
}

// MARK: - Welcome

private struct WelcomePage: View {
    let appleWasStopped: Bool
    /// Any of the three ways on agrees to the privacy policy.
    let onContinue: () -> Void
    let onNewAccount: (PendingAuth) -> Void
    let onSignUp: () -> Void
    let onLogIn: () -> Void

    @StateObject private var apple: AppleFlow
    @State private var showPrivacy = false
    @FocusState private var focus: AuthField?
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 54

    init(service: AccountService, apple: AppleIDProviding, appleWasStopped: Bool,
         onContinue: @escaping () -> Void, onNewAccount: @escaping (PendingAuth) -> Void,
         onSignUp: @escaping () -> Void, onLogIn: @escaping () -> Void) {
        _apple = StateObject(wrappedValue: AppleFlow(service: service, apple: apple))
        self.appleWasStopped = appleWasStopped
        self.onContinue = onContinue
        self.onNewAccount = onNewAccount
        self.onSignUp = onSignUp
        self.onLogIn = onLogIn
    }

    private func leave(_ next: () -> Void) {
        apple.cancel()
        onContinue()
        next()
    }

    var body: some View {
        AuthPage(hasTopBar: false, focus: $focus) {
            VStack(spacing: 0) {
                Spacer(minLength: 28)
                AppLogo(size: 104, glows: true)
                Text("SmartSalat")
                    .font(Theme.exactFont(size: min(titleSize, 64), .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(AuthTone.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 10)
                Text("Build a prayer streak that lasts.\nBring your friends with you.")
                    .font(.body)
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(AuthTone.subtle)
                    .padding(.top, -8)
                Spacer(minLength: 28)
            }
            .frame(maxHeight: .infinity)
        } footer: {
            VStack(spacing: 0) {
                if let problem = apple.problem {
                    AuthProblemText(problem: problem).padding(.bottom, 14)
                } else if appleWasStopped {
                    AuthNote(icon: "checkmark.shield.fill",
                             text: "You're signed out, because SmartSalat no longer has access to your Apple ID. Your streak, friends and history are safe. Log in again any time.")
                        .padding(.bottom, 16)
                }
                AppleButton(isWorking: apple.isWorking) { onContinue(); apple.submit() }
                    .padding(.bottom, 12)
                AuthButton(title: "Sign up with email") { leave(onSignUp) }
                    .padding(.bottom, 8)
                AuthLink("Log in", after: "Already have an account?") { leave(onLogIn) }
                AuthLink("Privacy Policy", after: "By continuing you agree to our", font: .caption) {
                    showPrivacy = true
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: apple.problem)
        .onAppear(perform: apple.prepare)
        .onChange(of: apple.newAccount) { _, new in if let new { onNewAccount(new) } }
        .reports(apple.problem, $focus)
        .sheet(isPresented: $showPrivacy) {
            NavigationStack {
                PrivacyPolicyView()
                    .navigationTitle("Privacy Policy")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

// MARK: - Log in

private struct LogInPage: View {
    @StateObject private var flow: LogInFlow
    @StateObject private var apple: AppleFlow
    @Binding var email: String
    let passwordWasReset: Bool
    let onNewAccount: (PendingAuth) -> Void
    let onForgot: () -> Void
    let onSignUp: () -> Void
    @FocusState private var focus: AuthField?

    init(service: AccountService, apple: AppleIDProviding, email: Binding<String>, passwordWasReset: Bool,
         onNewAccount: @escaping (PendingAuth) -> Void,
         onForgot: @escaping () -> Void, onSignUp: @escaping () -> Void) {
        _flow = StateObject(wrappedValue: LogInFlow(service: service, email: email.wrappedValue))
        _apple = StateObject(wrappedValue: AppleFlow(service: service, apple: apple))
        _email = email
        self.passwordWasReset = passwordWasReset
        self.onNewAccount = onNewAccount
        self.onForgot = onForgot
        self.onSignUp = onSignUp
    }

    var body: some View {
        AuthPage(hasTopBar: false, focus: $focus) {
            VStack(spacing: 0) {
                AppLogo(size: 70, glows: true)
                    .padding(.top, 44)
                Text("Welcome back")
                    .font(Theme.font(size: 38, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(AuthTone.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 6)
                Text("Your streak is waiting 🔥")
                    .font(.callout)
                    .foregroundStyle(AuthTone.subtle)
                    .accessibilityLabel("Your streak is waiting")

                if passwordWasReset {
                    AuthRule(text: "Password changed. Log in with your new one.", isMet: true)
                        .padding(.top, 20)
                }

                VStack(spacing: 12) {
                    AuthTextField(kind: .email, label: "Email", text: $flow.email, field: .email,
                                  focus: $focus, problem: flow.problem) { focus = .password }
                    AuthTextField(kind: .password, label: "Password", text: $flow.password,
                                  field: .password, focus: $focus, problem: flow.problem,
                                  submitLabel: .go, onSubmit: flow.submit)
                }
                .padding(.top, passwordWasReset ? 14 : 40)

                AuthLink("Forgot password?") { leave(onForgot) }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 4)
                    .padding(.bottom, 6)

                if let problem = flow.problem, problem.place == .form {
                    AuthProblemText(problem: problem).padding(.bottom, 12)
                }

                // One way in at a time.
                AuthButton(title: "Log in", isWorking: flow.isWorking, action: flow.submit)
                    .disabled(apple.isWorking)
                AuthOr().padding(.vertical, 18)
                AppleButton(isWorking: apple.isWorking, action: continueWithApple)
                    .disabled(flow.isWorking)
                if let problem = apple.problem {
                    AuthProblemText(problem: problem).padding(.top, 12)
                }
            }
        } footer: {
            AuthLink("Create an account", after: "New here?") { leave(onSignUp) }
        }
        .animation(.easeOut(duration: 0.2), value: apple.problem)
        .onAppear(perform: apple.prepare)
        .onChange(of: apple.newAccount) { _, new in
            // Emptied first, or iOS would offer to save a password that was never used.
            if let new { flow.abandon { onNewAccount(new) } }
        }
        .reports(flow.problem, $focus)
        .reports(apple.problem, $focus)
    }

    private func continueWithApple() {
        focus = nil
        flow.problem = nil
        apple.submit()
    }

    private func leave(_ next: @escaping () -> Void) {
        apple.cancel()
        flow.abandon {
            email = flow.email
            next()
        }
    }
}
