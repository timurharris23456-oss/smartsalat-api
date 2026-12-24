//
//  AppleIDFake.swift
//  salattracker
//
//  Debug builds only: stands in for Apple's sheet when trying the app against a
//  server on this computer, which signs made-up tokens. Launch with, for example,
//  `-FAKE_APPLE_USER 1 -FAKE_APPLE_EMAIL a@example.test -FAKE_APPLE_NAME "Noor Ahmed"`.
//  Does nothing unless the server is on this computer.
//

#if DEBUG
import AuthenticationServices

@MainActor
final class FakeAppleID: AppleIDProviding {
    private let server: URL

    private static func setting(_ name: String) -> String? {
        UserDefaults.standard.string(forKey: "FAKE_APPLE_" + name)
    }

    init?() {
        let server = APIClient().baseURL
        guard Self.setting("USER") != nil, server.host() == "127.0.0.1" else { return nil }
        self.server = server
    }

    func ask(nonce: String, wantsNameAndEmail: Bool) async throws -> AppleProof? {
        try await Task.sleep(for: .seconds(0.6))   // about as long as the sheet takes to come and go
        switch Self.setting("ANSWER") {
        case "cancel": return nil
        case "fail": throw AppleIDFailure()
        default: break
        }
        let user = Self.setting("USER") ?? ""
        var url = URLComponents(url: server.appendingPathComponent("__test/apple"), resolvingAgainstBaseURL: false)!
        url.queryItems = ["user": user, "email": Self.setting("EMAIL") ?? "", "nonce": nonce,
                          "bad": Self.setting("BAD") ?? ""].map { URLQueryItem(name: $0, value: $1) }
        let (data, _) = try await URLSession.shared.data(from: url.url!)
        struct Answer: Decodable { let token: String; let code: String; let isFirst: Bool }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        // Like Apple: the name comes only the first time.
        let name = answer.isFirst && wantsNameAndEmail
            ? Self.setting("NAME").flatMap { try? PersonNameComponents($0) } : nil
        return AppleProof(userID: user, identityToken: answer.token, authorizationCode: answer.code,
                          nonce: nonce, name: name)
    }

    func state(of userID: String) async -> ASAuthorizationAppleIDProvider.CredentialState? {
        Self.setting("STATE") == "revoked" ? .revoked : .authorized
    }
}
#endif
