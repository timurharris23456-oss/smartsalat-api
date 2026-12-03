//
//  ForcedUsernameView.swift
//  salattracker
//
//  A one-time, blocking screen shown when the signed-in user's current username
//  no longer satisfies the rule (the allowed length shrank to 12). They must
//  pick a valid, available name. The backend treats this as a forced rename, so
//  it doesn't start the 30-day cooldown. The screen dismisses itself once the
//  username becomes valid.
//

import SwiftUI

struct ForcedUsernameView: View {
    @ObservedObject var auth: AuthManager

    @State private var text = ""
    @State private var status: Status = .idle
    @State private var checkTask: Task<Void, Never>?
    @State private var isChanging = false
    @State private var errorMessage: String?

    enum Status: Equatable { case idle, checking, available, unavailable(String) }

    private var normalized: String { Username.normalized(text) }
    private var canSubmit: Bool { status == .available && !isChanging }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 40)

                    VStack(spacing: 10) {
                        ZStack {
                            Circle().fill(Theme.primary.opacity(0.15)).frame(width: 100, height: 100)
                            Image(systemName: "person.text.rectangle.fill")
                                .font(.system(size: 40)).foregroundStyle(Theme.primary)
                        }
                        Text("Pick a New Username")
                            .font(Theme.font(.largeTitle, .bold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.text)
                        Text("Usernames are now \(Username.rule). Your current name “\(auth.username ?? "")” no longer fits — please choose a new one.")
                            .font(Theme.font(.body))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.subtle)
                            .padding(.horizontal, 8)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "person.fill").foregroundStyle(Theme.subtle).frame(width: 22)
                            TextField("New username", text: $text)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                        }
                        .padding()
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        statusRow
                    }

                    if let errorMessage {
                        Text(errorMessage).font(Theme.font(.footnote)).foregroundStyle(.red)
                    }

                    Button(action: performChange) {
                        HStack(spacing: 8) {
                            if isChanging { ProgressView().tint(.white) }
                            Text("Save Username").font(Theme.font(.headline))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(canSubmit ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.subtle),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!canSubmit)

                    Spacer(minLength: 24)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: text) { _, _ in scheduleCheck() }
    }

    @ViewBuilder private var statusRow: some View {
        switch status {
        case .idle:
            EmptyView()
        case .checking:
            Label("Checking…", systemImage: "ellipsis").font(Theme.font(.footnote)).foregroundStyle(Theme.subtle)
        case .available:
            Label("Available", systemImage: "checkmark.circle.fill").font(Theme.font(.footnote)).foregroundStyle(Theme.accent)
        case .unavailable(let reason):
            Label(reason, systemImage: "xmark.circle.fill").font(Theme.font(.footnote)).foregroundStyle(.red)
        }
    }

    /// Debounced availability check: validate format locally, then ask the server.
    private func scheduleCheck() {
        errorMessage = nil
        checkTask?.cancel()
        let name = normalized
        if name.isEmpty { status = .idle; return }
        if name == (auth.username ?? "") {
            status = .unavailable("This is already your username"); return
        }
        if !Username.isValid(name) { status = .unavailable(Username.rule); return }
        status = .checking
        checkTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            let result = await auth.checkUsernameAvailable(name)
            if Task.isCancelled || normalized != name { return }
            if let result {
                status = result.available ? .available : .unavailable(result.reason ?? "Not available")
            } else {
                status = .unavailable("Couldn't check — try again")
            }
        }
    }

    private func performChange() {
        isChanging = true
        errorMessage = nil
        Task {
            do {
                try await auth.changeUsername(to: normalized)
                // Success → auth.username becomes valid → this screen dismisses.
            } catch {
                errorMessage = error.localizedDescription
            }
            isChanging = false
        }
    }
}
