//
//  AppleID.swift
//  salattracker
//
//  Continue with Apple: opening Apple's sheet, and what comes back from it. The
//  rest of the app only knows the small protocol here, so everything around the
//  sheet can be tested without it.
//

import AuthenticationServices
import CryptoKit
import UIKit

/// What Apple hands over once someone agrees. The server believes only the signed
/// token; the user ID stays on this phone, to notice when access is taken away.
struct AppleProof {
    let userID: String
    let identityToken: String
    let authorizationCode: String
    /// The server's one-time number that the token was made for.
    let nonce: String
    /// Only the very first time.
    var name: PersonNameComponents?
}

@MainActor
protocol AppleIDProviding: AnyObject {
    /// Shows Apple's sheet. Nil if the person closed it again.
    func ask(nonce: String, wantsNameAndEmail: Bool) async throws -> AppleProof?
    /// Whether this Apple ID still allows SmartSalat; nil if that can't be told now.
    func state(of userID: String) async -> ASAuthorizationAppleIDProvider.CredentialState?
}

/// Apple's sheet didn't lead anywhere, and not because it was closed.
struct AppleIDFailure: LocalizedError {
    var errorDescription: String? {
        "Apple couldn't confirm it's you. Check that you're signed in to Apple in Settings, then try again."
    }
}

@MainActor
final class AppleID: NSObject, AppleIDProviding {
    private var controller: ASAuthorizationController?
    private var waiting: CheckedContinuation<ASAuthorization?, Error>?

    static func provider() -> AppleIDProviding {
        #if DEBUG
        if let fake = FakeAppleID() { return fake }
        #endif
        return AppleID()
    }

    func ask(nonce: String, wantsNameAndEmail: Bool) async throws -> AppleProof? {
        guard waiting == nil else { return nil }
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = wantsNameAndEmail ? [.fullName, .email] : []
        request.nonce = Self.sha256(nonce)
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        defer { self.controller = nil }

        let answer = try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            controller.performRequests()
        }
        guard let answer else { return nil }
        guard let credential = answer.credential as? ASAuthorizationAppleIDCredential,
              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
            throw AppleIDFailure()
        }
        return AppleProof(
            userID: credential.user, identityToken: token,
            authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) } ?? "",
            nonce: nonce, name: credential.fullName)
    }

    func state(of userID: String) async -> ASAuthorizationAppleIDProvider.CredentialState? {
        try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: userID)
    }

    /// Apple gets the hash; only we and our server know the number itself.
    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func finish(_ result: Result<ASAuthorization?, Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }
}

extension AppleID: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithAuthorization authorization: ASAuthorization) {
        finish(.success(authorization))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        // Closing the sheet is an answer, not a problem.
        let closed = (error as? ASAuthorizationError)?.code == .canceled
        finish(closed ? .success(nil) : .failure(AppleIDFailure()))
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
    }
}

// MARK: - The name Apple gives once

/// Apple tells us someone's name only the first time they agree, so it is kept
/// until their account has one. In the Keychain, so it even outlasts deleting the
/// app halfway through.
struct AppleName: Codable, Equatable {
    let userID: String
    let name: String

    static func save(_ name: String, for userID: String) {
        guard let data = try? JSONEncoder().encode(AppleName(userID: userID, name: name)) else { return }
        SharedKeychain.appleName = String(data: data, encoding: .utf8)
    }

    /// Never someone else's: another person may use this phone next.
    static func load(for userID: String) -> String? {
        guard let data = SharedKeychain.appleName.map({ Data($0.utf8) }),
              let saved = try? JSONDecoder().decode(AppleName.self, from: data),
              saved.userID == userID else { return nil }
        return saved.name
    }

    static func clear() { SharedKeychain.appleName = nil }
}
