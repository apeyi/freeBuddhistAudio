import Foundation
import CryptoKit

/// PKCE (RFC 7636) and the authorize/redirect URL rules. Pure; unit-tested in
/// `PkceTests`. Mirrors Android's `Pkce`.
enum Pkce {
    static let redirectHost = "www.freebuddhistaudio.com"
    static let redirectPath = "/app/auth"
    static let redirectURI = "https://www.freebuddhistaudio.com/app/auth"
    static let authorizeURL = "https://www.freebuddhistaudio.com/api/v2/auth/authorize"

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func randomURLSafe(bytes: Int) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &b)
        return base64URL(Data(b))
    }

    /// The S256 code challenge for a verifier.
    static func challenge(_ verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func authorizeURL(clientId: String, verifier: String, state: String) -> URL? {
        var c = URLComponents(string: authorizeURL)
        c?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_challenge", value: challenge(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            // Always show the login form, so whoever holds the phone signs in as themselves
            // even when the browser still has someone else's session (shared phones).
            URLQueryItem(name: "prompt", value: "login"),
        ]
        return c?.url
    }

    enum Redirect: Equatable {
        case code(String)
        /// The server returned an error, or the state doesn't match the sign-in this app started.
        case rejected(String)
    }

    /// Checks the redirect's `state` against the one this app sent, then yields the code.
    static func parseRedirect(_ url: URL, expectedState: String?) -> Redirect {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let expectedState, !expectedState.isEmpty else { return .rejected("no sign-in in progress") }
        guard value("state") == expectedState else { return .rejected("state mismatch") }
        if let error = value("error"), !error.isEmpty { return .rejected(error) }
        guard let code = value("code"), !code.isEmpty else { return .rejected("no code") }
        return .code(code)
    }

    /// iOS reports both "the listener closed the sign-in sheet" and "iOS would not show it"
    /// (the phone has not yet linked this app to FBA's website) as the same cancel code. Only
    /// the second comes with a reason, and only the second deserves a message.
    static func sheetWasRefused(failureReason: String?) -> Bool {
        !(failureReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// How long to back off after a 429. Pure; mirrors Android's `RetryAfter`.
enum RetryAfter {
    static func delaySeconds(_ header: String?) -> Double {
        let seconds = header.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } ?? 1
        return min(max(seconds, 0.5), 5)
    }
}
