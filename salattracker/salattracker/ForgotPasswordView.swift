//
//  ForgotPasswordView.swift
//  salattracker
//
//  Reset a forgotten password: the account's email, then the code we send there and
//  a new password. The server says the code was sent even for an email it doesn't
//  know, so nobody can find out who has an account, and this page can't tell either.
//

import SwiftUI

struct ForgotPasswordView: View {
    @StateObject private var flow: ResetFlow
    @Binding var email: String
    let onBack: () -> Void
    let onReset: () -> Void

    @FocusState private var focus: AuthField?
    @State private var showsAddress = false
    @Environment(\.openURL) private var openURL

    init(service: AccountService, email: Binding<String>, resuming pending: PendingAuth?,
         onBack: @escaping () -> Void, onReset: @escaping () -> Void) {
        _flow = StateObject(wrappedValue: ResetFlow(service: service, email: email.wrappedValue,
                                                    resuming: pending))
        _email = email
        self.onBack = onBack
        self.onReset = onReset
    }

    var body: some View {
        ZStack {
            switch flow.step {
            case .email: emailStep.transition(.opacity)
            case .code: codeStep.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: flow.step)
        .animation(.easeOut(duration: 0.2), value: flow.problem)
        .onChange(of: flow.isDone) { _, isDone in
            guard isDone else { return }
            email = flow.address
            onReset()
        }
        .reports(flow.problem, $focus)
        .announcesPage(flow.step)
    }

    private func leave() {
        flow.abandon {
            if !flow.email.isEmpty { email = flow.email }
            onBack()
        }
    }

    // MARK: 1. The email

    private var emailStep: some View {
        AuthPage(back: ("Back to log in", leave), focus: $focus) {
            VStack(spacing: 0) {
                AuthTitle("Forgot your password?", "No problem. We'll email you a code to set a new one.")
                AuthTextField(kind: .email, label: "Email", text: $flow.email, field: .email,
                              focus: $focus, problem: flow.problem, submitLabel: .send,
                              onSubmit: flow.sendCode)
                    .padding(.top, 24)
                if let problem = flow.problem, problem.place == .form {
                    AuthProblemText(problem: problem).padding(.top, 12)
                }
                AuthButton(title: "Send code", isWorking: flow.isWorking, action: flow.sendCode)
                    .padding(.top, 18)
                AuthLink("Back to log in", action: leave)
                    .padding(.top, 10)
            }
        } footer: {
            AuthLink("Need help?", font: .footnote, action: askForHelp)
        }
        .opensKeyboard(for: .email, $focus)
        .alert("Email us", isPresented: $showsAddress) {
            Button("Copy address") { UIPasteboard.general.string = Support.email }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Write to \(Support.email) and we'll help you get back in.")
        }
    }

    /// For anyone a code can't reach, such as an old account without an email.
    private func askForHelp() {
        openURL(Support.logInHelp) { opened in
            if !opened { showsAddress = true }   // no mail app set up
        }
    }

    // MARK: 2. The code and a new password

    private var codeStep: some View {
        AuthPage(back: ("Back", { flow.backToEmail() }), isWorking: flow.isWorking, focus: $focus) {
            VStack(spacing: 0) {
                AuthTitle("Check your email", sentTo)
                AuthCodeBoxes(code: $flow.code, isLocked: flow.isWorking, problem: flow.problem,
                              focus: $focus)
                    .padding(.top, 24)
                AuthTextField(kind: .newPassword, label: "New password", text: $flow.password,
                              field: .newPassword, focus: $focus, problem: flow.problem,
                              saysProblem: false, submitLabel: .go, onSubmit: flow.submit)
                    .background { PasswordOwner(email: flow.address) }
                    .padding(.top, 14)
                AuthRule(text: "At least \(Password.minLength) characters",
                         isMet: Password.isValid(flow.password),
                         isWrong: flow.problem?.place == .newPassword)
                    .padding(.top, 12)
                if let problem = flow.problem, problem.place == .form {
                    AuthProblemText(problem: problem).padding(.top, 12)
                }
                AuthButton(title: "Save new password", isWorking: flow.isWorking, action: flow.submit)
                    .padding(.top, 18)
                AuthResend(sentAt: flow.codeSentAt, isWorking: flow.isWorking, action: flow.sendCode)
                    .padding(.top, 10)
            }
        } footer: {
            EmptyView()
        }
        .opensKeyboard(for: .code, $focus)
        .onChange(of: flow.wantsPassword) { _, _ in focus = .newPassword }
    }

    private var sentTo: Text {
        let address = Text(verbatim: flow.address).fontWeight(.semibold).foregroundStyle(AuthTone.text)
        return Text("If ") + address + Text(" has an account, a code is on its way.")
    }
}

/// Where to write when something in the app can't be sorted out alone.
enum Support {
    static let email = "support@smartsalat.app"
    static let logInHelp = URL(string: "mailto:\(email)?subject=Help%20logging%20in")!
}
