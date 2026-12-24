//
//  AuthComponents.swift
//  salattracker
//
//  Shared building blocks for the email-auth screens (login, sign-up, password
//  reset, and the one-time account-setup screens): a styled input row, the
//  primary action button, a 6-digit code field, and a resend-with-cooldown
//  button. All match the app's warm amber/surface theme.
//

import SwiftUI

extension Text {
    /// The hint inside an empty field. iOS's own grey is too faint on dark fields.
    static func fieldHint(_ hint: String) -> Text {
        Text(hint).foregroundStyle(Theme.subtle)
    }
}

/// A rounded input row (icon + field) matching the app's login style.
struct AuthField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var secure = false
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType? = nil
    var autocapitalization: TextInputAutocapitalization = .never
    var submitLabel: SubmitLabel = .done
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Theme.subtle)
                .frame(width: 22)
            Group {
                if secure {
                    SecureField(placeholder, text: $text, prompt: .fieldHint(placeholder))
                } else {
                    TextField(placeholder, text: $text, prompt: .fieldHint(placeholder))
                        .textInputAutocapitalization(autocapitalization)
                }
            }
            .keyboardType(keyboard)
            .textContentType(contentType)
            .autocorrectionDisabled()
            .submitLabel(submitLabel)
            .onSubmit { onSubmit?() }
        }
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The app's primary filled action button, with a working spinner + enabled state.
struct AuthPrimaryButton: View {
    let title: String
    var working = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if working { ProgressView().tint(Theme.onFill) }
                Text(title).font(Theme.font(.headline))
            }
            .foregroundStyle(Theme.onFill)
            .frame(maxWidth: .infinity)
            .padding()
            .background(enabled ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.subtle),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled || working)
    }
}

/// A 6-digit verification-code entry: large, centered, monospaced, number pad.
struct CodeField: View {
    @Binding var code: String

    var body: some View {
        TextField("", text: $code)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .multilineTextAlignment(.center)
            .font(Theme.monoNumber(size: 32, .bold, rounded: true))
            .tracking(8)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onChange(of: code) { _, new in
                let digits = String(new.filter(\.isNumber).prefix(6))
                if digits != code { code = digits }
            }
    }
}

/// "Resend code" with a 60-second cooldown (the backend enforces the same).
/// Starts counting down on appear, since the first code was just sent.
struct ResendButton: View {
    let send: () async -> Void
    @State private var secondsLeft = 60

    var body: some View {
        Button {
            Task {
                await send()
                secondsLeft = 60
            }
        } label: {
            Text(secondsLeft > 0 ? "Resend code in \(secondsLeft)s" : "Resend code")
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(secondsLeft > 0 ? Theme.subtle : Theme.primary)
        }
        .disabled(secondsLeft > 0)
        .task(id: secondsLeft) {
            guard secondsLeft > 0 else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { secondsLeft -= 1 }
        }
    }
}
