import Foundation
import Combine

struct AuthState: Equatable {
    var loggedIn = false
    var username = ""
    var email = ""
    var avatarUrl = ""
    var isOrderMember = false
    /// True while the stored session is being verified at startup.
    var checking = false
}

/// Where a browser sign-in has got to, for the sign-in screen.
enum SignInStatus: Equatable {
    case idle
    /// The browser sheet is up, or the code is being swapped for tokens.
    case inProgress
    case failed(String)
}

/// The listener's FBA account. Signing in happens in the system browser (`V2Auth`);
/// the app only ever holds tokens (`TokenStore`), never the password. The profile
/// from `/me` is remembered so the account still shows offline.
/// Mirrors Android's `AuthRepository`.
@MainActor
final class AuthRepository: ObservableObject {
    static let shared = AuthRepository()

    /// Triratna's account pages (opened in the browser).
    static let forgotDetailsURL = URL(string: "https://thebuddhistcentre.com/user/password")!

    @Published private(set) var state = AuthState()
    @Published private(set) var signInStatus: SignInStatus = .idle
    /// Why the last sign-in stopped, in technical words. Shown in debug builds only.
    @Published private(set) var signInDetail: String?
    var isLoggedIn: Bool { state.loggedIn }

    private let defaults = UserDefaults.standard
    private let tokens = TokenStore.shared
    private enum Key {
        static let name = "auth_profile_name", email = "auth_profile_email"
        static let avatar = "auth_profile_avatar", order = "auth_profile_order"
    }

    init() {
        state = storedState(checking: tokens.isLoggedIn)
        // The refresh token was refused (expired, or revoked elsewhere): the session is over.
        tokens.onSignedOut = { Task { @MainActor in AuthRepository.shared.forgetLocally() } }
        if tokens.isLoggedIn { Task { await refresh() } }
    }

    /// Opens the browser to sign in, then loads the account. The outcome is in `signInStatus`.
    func signIn() async {
        guard signInStatus != .inProgress else { return }
        guard V2Auth.isSupported else {
            signInStatus = .failed("Signing in needs iOS 17.4 or later. You can update in Settings, General, Software Update.")
            return
        }
        signInStatus = .inProgress
        let outcome = await V2Auth.shared.signIn()
        signInDetail = await V2Auth.shared.lastSignInError
        switch outcome {
        case .ok:
            state = AuthState(loggedIn: true, checking: true)
            await refresh()
            await ContentRepository.shared.onSessionChanged()
            signInStatus = .idle
        case .cancelled:
            signInStatus = .idle
        case .unavailable:
            // iOS has not linked the app to FBA's website yet (it checks after an install),
            // so it will not open the sign-in page. Saying nothing looked like a dead button.
            signInStatus = .failed("Signing in isn't ready on this \(ThisDevice.name) yet. Please try again in a little while.")
        case .network:
            signInStatus = .failed("Couldn't finish signing in. Check your connection and try again.")
        case .rejected:
            signInStatus = .failed("Couldn't finish signing in. Please try again.")
        }
    }

    /// Re-check the session with FBA and refresh the profile (Order membership is as
    /// of the last sign-in). Without a connection the remembered profile is kept.
    @discardableResult
    func refresh() async -> Bool {
        guard tokens.isLoggedIn else {
            state = AuthState()
            return false
        }
        state.loggedIn = true
        state.checking = true
        if let me = try? await MeAPI.getMe() {
            defaults.set(me.displayName.isEmpty ? me.username : me.displayName, forKey: Key.name)
            defaults.set(me.email ?? "", forKey: Key.email)
            defaults.set(me.avatar ?? "", forKey: Key.avatar)
            defaults.set(me.isOrderMember, forKey: Key.order)
        }
        // A 401 after a refused refresh has already signed the user out (TokenStore.onSignedOut).
        state = tokens.isLoggedIn ? storedState(checking: false) : AuthState()
        return tokens.isLoggedIn
    }

    /// Sign out on this device. Other devices and the website session are untouched.
    func logout() async {
        if tokens.isLoggedIn { await V2Auth.shared.revoke() }
        tokens.clear()
        forgetLocally()
    }

    private func forgetLocally() {
        for k in [Key.name, Key.email, Key.avatar, Key.order] { defaults.removeObject(forKey: k) }
        state = AuthState()
        Task { await ContentRepository.shared.onSessionChanged() }
    }

    private func storedState(checking: Bool) -> AuthState {
        AuthState(loggedIn: tokens.isLoggedIn,
                  username: defaults.string(forKey: Key.name) ?? "",
                  email: defaults.string(forKey: Key.email) ?? "",
                  avatarUrl: defaults.string(forKey: Key.avatar) ?? "",
                  isOrderMember: defaults.bool(forKey: Key.order),
                  checking: checking && tokens.isLoggedIn)
    }
}

/// Whether the user is a paying member (downloads, later transcript search).
/// Neither the store subscription nor an FBA-account entitlement exists yet;
/// this is the single seam both plug into later.
@MainActor
final class MembershipRepository: ObservableObject {
    static let shared = MembershipRepository()
    @Published var isMember = false
}
