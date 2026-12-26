//
//  SignUpView.swift
//  salattracker
//
//  Create an account in three steps: email and password, the 6-digit code we email
//  (which creates the account), then the name and photo friends will see. The
//  steps themselves live in SignUpFlow.
//

import SwiftUI

struct SignUpView: View {
    @StateObject private var flow: SignUpFlow
    @Binding var email: String
    @Binding var step: Int
    let onLogIn: () -> Void
    let onBack: () -> Void

    @FocusState private var focus: AuthField?
    @State private var asksToLeave = false
    @State private var showPrivacy = false

    init(service: AccountService, email: Binding<String>, step: Binding<Int>,
         resuming pending: PendingAuth?, onLogIn: @escaping () -> Void, onBack: @escaping () -> Void) {
        _flow = StateObject(wrappedValue: SignUpFlow(
            service: service, email: email.wrappedValue, resuming: pending,
            token: pending?.step == .signupName ? SharedKeychain.pendingSignupToken : nil))
        _email = email
        _step = step
        self.onLogIn = onLogIn
        self.onBack = onBack
    }

    var body: some View {
        ZStack {
            switch flow.step {
            case .account: accountStep.transition(.opacity)
            case .code: codeStep.transition(.opacity)
            case .name: nameStep.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: flow.step)
        .animation(.easeOut(duration: 0.2), value: flow.problem)
        .onAppear { step = flow.step.rawValue }
        .onChange(of: flow.step) { _, new in step = new.rawValue }
        .reports(flow.problem, $focus)
        .announcesPage(flow.step)
    }

    private func logIn() { leave(onLogIn) }

    private func leave(_ next: @escaping () -> Void) {
        flow.abandon {
            email = flow.email
            next()
        }
    }

    // MARK: 1. Email and password

    private var accountStep: some View {
        AuthPage(back: ("Back", { leave(onBack) }), step: 1, focus: $focus) {
            VStack(spacing: 0) {
                AuthTitle("Create your account", "It's free and takes about a minute.")
                VStack(spacing: 12) {
                    AuthTextField(kind: .email, label: "Email", text: $flow.email, field: .email,
                                  focus: $focus, problem: flow.problem, onProblemLogIn: logIn) {
                        focus = .password
                    }
                    AuthTextField(kind: .newPassword, label: "Password", text: $flow.password,
                                  field: .password, focus: $focus, problem: flow.problem,
                                  saysProblem: false, submitLabel: .go, onSubmit: flow.submitAccount)
                }
                .padding(.top, 52)
                // The rule is the message here: no need to say it twice.
                AuthRule(text: "At least \(Password.minLength) characters",
                         isMet: Password.isValid(flow.password), isWrong: flow.problem?.place == .password)
                    .padding(.top, 12)
                formProblem
                AuthButton(title: "Continue", isWorking: flow.isWorking, action: flow.submitAccount)
                    .padding(.top, 18)
            }
        } footer: {
            VStack(spacing: 0) {
                AuthLink("Log in", after: "Already have an account?", action: logIn)
                AuthLink("Privacy Policy", after: "By continuing you agree to our", font: .caption) {
                    focus = nil
                    showPrivacy = true
                }
            }
        }
        .privacyPolicy(isPresented: $showPrivacy)
        .opensKeyboard(for: flow.email.isEmpty ? .email : .password, $focus)
    }

    // MARK: 2. The code

    private var codeStep: some View {
        AuthCodePage(email: flow.email, code: $flow.code, codeSentAt: flow.codeSentAt,
                     isWorking: flow.isWorking, problem: flow.problem, focus: $focus,
                     onVerify: flow.submitCode, onResend: flow.resend, onChangeEmail: flow.backToAccount,
                     onLogIn: logIn)
    }

    // MARK: 3. Name and photo

    private var nameStep: some View {
        AuthNamePage(title: "What should friends call you?",
                     detail: "This is how you'll show up in SalatStreaks.",
                     button: "Start my streak", name: $flow.name, photo: $flow.photo, streak: 0,
                     step: flow.usesApple ? nil : 3,
                     isWorking: flow.isWorking, problem: flow.problem, focus: $focus,
                     back: ("Finish later", { focus = nil; asksToLeave = true }), onLogIn: leaveForLogIn,
                     onSubmit: flow.finish) { EmptyView() }
            .alert("Finish later?", isPresented: $asksToLeave) {
                Button("Finish later", action: leaveForLogIn)
                Button("Keep going", role: .cancel) {}
            } message: {
                Text("Your account is ready. \(flow.usesApple ? "Continue with Apple" : "Log in") any time to choose your name and start your streak.")
            }
    }

    private func leaveForLogIn() {
        flow.finishLater()
        // Someone who came with Apple has no password to go with their email.
        if !flow.usesApple { email = flow.email }
        onLogIn()
    }

    @ViewBuilder private var formProblem: some View {
        if let problem = flow.problem, problem.place == .form {
            AuthProblemText(problem: problem).padding(.top, 12)
        }
    }
}
