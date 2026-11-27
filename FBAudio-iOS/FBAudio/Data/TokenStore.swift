import Foundation
import Security

/// Keychain store for the v2 OAuth tokens. The access and refresh tokens are
/// long-lived secrets, so they live in the Keychain (this device only, available
/// after first unlock so background audio can still save positions), never in
/// UserDefaults. Thread-safe. Mirrors Android's `TokenStore`.
final class TokenStore: @unchecked Sendable {
    static let shared = TokenStore()

    private let service = "com.dharmachakra.fba.auth"
    private let lock = NSLock()
    private var memoAccess: String?
    private var memoLoaded = false
    private let defaults = UserDefaults.standard
    private let signedInKey = "v2_signed_in"

    /// Called when the session ends without the user asking (refresh token refused).
    var onSignedOut: (@Sendable () -> Void)?

    /// A cheap flag (no Keychain read) for "is there a session". The Keychain survives
    /// an app reinstall but UserDefaults doesn't, so a reinstall starts signed out.
    var isLoggedIn: Bool { defaults.bool(forKey: signedInKey) }

    var accessToken: String? {
        lock.lock(); defer { lock.unlock() }
        guard isLoggedIn else { return nil }
        if !memoLoaded { memoAccess = read("access"); memoLoaded = true }
        return memoAccess
    }

    var refreshToken: String? {
        guard isLoggedIn else { return nil }
        return read("refresh")
    }

    func save(accessToken: String, refreshToken: String) {
        lock.lock(); defer { lock.unlock() }
        write("access", accessToken)
        write("refresh", refreshToken)
        memoAccess = accessToken
        memoLoaded = true
        defaults.set(true, forKey: signedInKey)
    }

    /// Forget the tokens. `notify` tells the app the session ended on its own.
    func clear(notify: Bool = false) {
        lock.lock()
        delete("access"); delete("refresh")
        memoAccess = nil
        memoLoaded = true
        defaults.set(false, forKey: signedInKey)
        lock.unlock()
        if notify { onSignedOut?() }
    }

    // MARK: - Keychain

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func write(_ account: String, _ value: String) {
        delete(account)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    private func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
