import Foundation
import AuthenticationServices
import UIKit

/// Sign-in with the FBA API: OAuth 2.1 authorization code + PKCE over the website's
/// Triratna single sign-on. The sign-in runs in the system browser sheet
/// (`ASWebAuthenticationSession`), which hands back
/// `https://www.freebuddhistaudio.com/app/auth?code=…`; that code is exchanged
/// for tokens. Refreshes run one at a time because the server rotates the refresh
/// token on every use. Mirrors Android's `V2Auth`.
actor V2Auth {
    static let shared = V2Auth()

    /// `unavailable`: iOS would not show the sign-in sheet at all.
    enum Outcome { case ok, rejected, network, cancelled, unavailable }

    /// The technical reason the last sign-in stopped, for debug builds (the sign-in sheet shows
    /// it under the message) and bug reports. Nil after a sign-in that worked.
    private(set) var lastSignInError: String?

    /// The HTTPS callback the server requires only exists from iOS 17.4.
    static var isSupported: Bool {
        if #available(iOS 17.4, *) { return true }
        return false
    }

    /// Runs the whole sign-in: browser, then the code-for-tokens exchange.
    func signIn() async -> Outcome {
        guard #available(iOS 17.4, *) else { return .rejected }
        let verifier = Pkce.randomURLSafe(bytes: 64)
        let state = Pkce.randomURLSafe(bytes: 16)
        guard let url = Pkce.authorizeURL(clientId: ApiConfig.clientKey, verifier: verifier, state: state) else { return .rejected }

        lastSignInError = nil
        let callback: URL
        do {
            callback = try await WebSignIn.run(url)
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            lastSignInError = "browser sheet closed: \(e as NSError)"
            let reason = (e as NSError).userInfo[NSLocalizedFailureReasonErrorKey] as? String
            return Pkce.sheetWasRefused(failureReason: reason) ? .unavailable : .cancelled
        } catch {
            lastSignInError = "browser sheet failed: \(error as NSError)"
            return .network
        }
        guard case .code(let code) = Pkce.parseRedirect(callback, expectedState: state) else {
            lastSignInError = "unexpected return link"
            return .rejected
        }
        do {
            let t = try await AuthAPI.token(grantType: .authorizationCode, code: code, codeVerifier: verifier,
                                            redirectUri: Pkce.redirectURI, clientId: ApiConfig.clientKey,
                                            deviceName: String(await UIDevice.current.model.prefix(80)))
            TokenStore.shared.save(accessToken: t.accessToken, refreshToken: t.refreshToken)
            return .ok
        } catch {
            lastSignInError = "token exchange failed: \(error)"
            return Self.refused(error) ? .rejected : .network
        }
    }

    /// Swaps the refresh token for a new pair. `staleAccess` is the token the failed
    /// request carried: if another request has refreshed since, nothing more is needed.
    /// Only a refusal from the server ends the session; a network error keeps it.
    func refresh(staleAccess: String?) async -> Outcome {
        if let current = TokenStore.shared.accessToken, let staleAccess, current != staleAccess { return .ok }
        guard let rt = TokenStore.shared.refreshToken else { return .rejected }
        do {
            let t = try await AuthAPI.token(grantType: .refreshToken, refreshToken: rt, clientId: ApiConfig.clientKey)
            TokenStore.shared.save(accessToken: t.accessToken, refreshToken: t.refreshToken)
            return .ok
        } catch {
            return Self.refused(error) ? .rejected : .network
        }
    }

    /// Ends this device's session on the server. Best effort.
    func revoke() async {
        try? await AuthAPI.revoke()
    }

    /// The token endpoint said no (invalid_grant and friends), as opposed to "try again later" (429).
    static func refused(_ error: Error) -> Bool {
        if case ErrorResponse.error(let code, _, _, _) = error { return code == 400 || code == 401 || code == 403 }
        return false
    }
}

/// Presents the browser sheet and returns the callback URL.
@available(iOS 17.4, *)
@MainActor
private final class WebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private static var current: WebSignIn?   // keeps the session alive while the sheet is up

    static func run(_ url: URL) async throws -> URL {
        let holder = WebSignIn()
        current = holder
        defer { current = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callback: .https(host: Pkce.redirectHost, path: Pkce.redirectPath)
            ) { callbackURL, error in
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: error ?? URLError(.unknown))
                }
            }
            session.presentationContextProvider = holder
            // Share Safari's cookies: someone already signed in to FBA in Safari isn't asked again.
            session.prefersEphemeralWebBrowserSession = false
            holder.session = session
            if !session.start() {
                continuation.resume(throwing: URLError(.cannotConnectToHost))
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
