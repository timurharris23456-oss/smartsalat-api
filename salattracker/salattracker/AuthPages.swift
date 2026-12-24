//
//  AuthPages.swift
//  salattracker
//
//  Two pages that new accounts and older ones both go through: typing the emailed
//  code, and choosing the name and photo friends will see.
//

import PhotosUI
import SwiftUI

// MARK: - The code

struct AuthCodePage: View {
    let email: String
    @Binding var code: String
    let codeSentAt: Date
    let isWorking: Bool
    let problem: AuthProblem?
    var focus: FocusState<AuthField?>.Binding
    let onVerify: () -> Void
    let onResend: () -> Void
    let onChangeEmail: () -> Void
    var onLogIn: (() -> Void)? = nil

    var body: some View {
        AuthPage(back: ("Back", onChangeEmail), step: 2, isWorking: isWorking, focus: focus) {
            VStack(spacing: 0) {
                AuthTitle("Check your email",
                          Text("We sent a 6-digit code to\n")
                              + Text(verbatim: EmailAddress.normalized(email))
                                  .fontWeight(.semibold).foregroundStyle(AuthTone.text))
                AuthCodeBoxes(code: $code, isLocked: isWorking, problem: problem,
                              onProblemLogIn: onLogIn, focus: focus)
                    .padding(.top, 40)
                if let problem, problem.place == .form {
                    AuthProblemText(problem: problem, onLogIn: onLogIn).padding(.top, 14)
                }
                AuthButton(title: "Verify", isWorking: isWorking) { onVerify() }
                    .padding(.top, 24)
                AuthResend(sentAt: codeSentAt, isWorking: isWorking, action: onResend)
                    .padding(.top, 10)
                AuthLink("Use a different email", action: onChangeEmail)
                    .disabled(isWorking)
            }
        } footer: {
            EmptyView()
        }
        .opensKeyboard(for: .code, focus)
    }
}

// MARK: - Name and photo

struct AuthNamePage<Extra: View>: View {
    let title: String
    let detail: String
    let button: String
    @Binding var name: String
    /// The photo picked here, saved together with the name.
    @Binding var photo: Data?
    /// The photo the account already has.
    var savedPhoto: Data? = nil
    var photoNote = "You can add or change your photo later."
    let streak: Int
    var step: Int? = 3
    let isWorking: Bool
    let problem: AuthProblem?
    var focus: FocusState<AuthField?>.Binding
    var back: (label: String, action: () -> Void)? = nil
    var onLogIn: (() -> Void)? = nil
    let onSubmit: () -> Void
    @ViewBuilder var footer: Extra

    @State private var picked: PhotosPickerItem?
    @State private var photoFailed = false

    var body: some View {
        AuthPage(back: back, step: step, isWorking: isWorking, focus: focus) {
            VStack(spacing: 0) {
                AuthTitle(title, detail)
                photoButton.padding(.top, 34)
                AuthTextField(kind: .name, label: "Your name", text: $name, field: .name, focus: focus,
                              problem: problem, saysProblem: false, submitLabel: .done, onSubmit: onSubmit)
                    .padding(.top, 20)
                AuthRule(text: "2–20 letters (A–Z), numbers or spaces",
                         isMet: DisplayName.isValid(name), isWrong: problem?.place == .name)
                    .padding(.top, 10)
                Text(photoFailed ? "That photo couldn't be opened. Try another one."
                                 : photoNote)
                    .font(.footnote)
                    .foregroundStyle(photoFailed ? AuthTone.error : AuthTone.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                LeaderboardPreview(name: name, photo: photo ?? savedPhoto, streak: streak)
                    .padding(.top, 14)
                if let problem, problem.place == .form {
                    AuthProblemText(problem: problem, onLogIn: onLogIn).padding(.top, 12)
                }
                AuthButton(title: button, isWorking: isWorking, action: onSubmit)
                    .padding(.top, 18)
            }
        } footer: {
            footer
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                let raw = try? await item.loadTransferable(type: Data.self)
                let jpeg = raw.flatMap { ProfileImage.jpeg(from: $0) }
                photoFailed = jpeg == nil
                if let jpeg { photo = jpeg }
            }
        }
    }

    private var photoButton: some View {
        let shown = photo ?? savedPhoto
        let currentName = name
        return PhotosPicker(selection: $picked, matching: .images) {
            AuthAvatar(name: currentName, photo: shown, size: 108)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AuthTone.onButton)
                        .frame(width: 38, height: 38)
                        .background(.white, in: Circle())
                        .overlay(Circle().strokeBorder(Color(hex: 0x120D1C), lineWidth: 3))
                        .offset(x: 5, y: 3)
                }
        }
        .buttonStyle(PressableStyle())
        .disabled(isWorking)
        .accessibilityLabel(shown == nil ? "Add a profile photo" : "Change profile photo")
    }
}

/// The photo, or initials the way the leaderboard shows them.
private struct AuthAvatar: View {
    let name: String
    let photo: Data?
    let size: CGFloat

    private var initials: String {
        StreakEntry(id: "", name: name, streak: 0, completedToday: []).initials
    }

    var body: some View {
        Group {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(hex: 0xE8921C), Color(hex: 0xB3650B)],
                                   startPoint: .top, endPoint: .bottom)
                    if initials.isEmpty {
                        Image(systemName: "person.fill").font(.system(size: size * 0.4))
                    } else {
                        Text(initials)
                            .font(Theme.exactFont(size: size * 0.46, .bold))
                            .capCentered(size * 0.46)
                    }
                }
                .foregroundStyle(Color(hex: 0xFFF3DD))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// How their row on the SalatStreaks leaderboard will look, as they type.
struct LeaderboardPreview: View {
    let name: String
    let photo: Data?
    let streak: Int

    private var shownName: String { DisplayName.normalized(name) }

    var body: some View {
        HStack(spacing: 12) {
            Text("1.")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(AuthTone.amber)
            AuthAvatar(name: name, photo: photo, size: 32)
            Text(shownName.isEmpty ? "Your name" : shownName)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white.opacity(shownName.isEmpty ? 0.6 : 1))
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Text("🔥").font(.callout)
                Text("\(streak)")
                    .font(Theme.monoNumber(.callout, .bold))
                    .foregroundStyle(AuthTone.text)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
        .background(AuthTone.amber.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: AuthTone.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: AuthTone.corner, style: .continuous)
            .strokeBorder(AuthTone.amber.opacity(0.6), lineWidth: 1.2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your leaderboard row: number 1, \(shownName.isEmpty ? "your name" : shownName), \(streak) day streak")
    }
}

// MARK: - Opening the keyboard

private struct OpensKeyboard: ViewModifier {
    let field: AuthField
    let focus: FocusState<AuthField?>.Binding
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content.task {
            // Once the page has arrived. With VoiceOver, the heading comes first.
            guard !voiceOver else { return }
            try? await Task.sleep(for: .seconds(0.4))
            if !Task.isCancelled { focus.wrappedValue = field }
        }
    }
}

extension View {
    /// Starts typing in `field` as soon as the page is there.
    func opensKeyboard(for field: AuthField, _ focus: FocusState<AuthField?>.Binding) -> some View {
        modifier(OpensKeyboard(field: field, focus: focus))
    }
}
