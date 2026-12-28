import Foundation

/// When the "Please update the app" screen appears: only when FBA's `/meta` names a minimum version
/// for this platform that is clearly newer than this one. Anything unclear never blocks the listener.
/// Mirrors Android `UpdateRules`.
enum UpdateRules {
    /// Coming back to the app asks `/meta` again only after this long.
    static let checkInterval: TimeInterval = 60 * 60

    /// True when `installed` is older than `minimum`. An empty or malformed version is never "older".
    static func isUpdateRequired(installed: String?, minimum: String?) -> Bool {
        guard let have = parse(installed), let need = parse(minimum) else { return false }
        for i in 0..<max(have.count, need.count) {
            let h = i < have.count ? have[i] : 0
            let n = i < need.count ? need[i] : 0
            if h != n { return h < n }
        }
        return false
    }

    /// Whether to ask `/meta` now. `lastCheckedAt` is the last answer since the app started (nil:
    /// none yet). While the screen is up, every return to the app asks again, so it can go away.
    static func shouldCheck(lastCheckedAt: Date?, now: Date, blocked: Bool) -> Bool {
        guard let lastCheckedAt, !blocked else { return true }
        let since = now.timeIntervalSince(lastCheckedAt)
        return since < 0 || since >= checkInterval // below zero: the clock was changed
    }

    /// "1.2.3" to its numbers. A "-beta" or "+7" ending is left out; nil when it isn't a version.
    static func parse(_ version: String?) -> [Int64]? {
        guard let version else { return nil }
        let core = version.trimmingCharacters(in: .whitespacesAndNewlines).prefix { $0 != "-" && $0 != "+" }
        var numbers: [Int64] = []
        for part in core.split(separator: ".", omittingEmptySubsequences: false) {
            guard !part.isEmpty, part.allSatisfy({ ("0"..."9").contains($0) }), let number = Int64(part) else { return nil }
            numbers.append(number)
        }
        return numbers
    }
}

/// The app's page in the App Store.
enum AppStoreLink {
    /// The number in the App Store address (`apps.apple.com/app/id…`), shown in App Store Connect
    /// under App Information as "Apple ID". Not known yet: fill it in here before the public release.
    static let appId: String? = nil

    /// Where "Update" goes when the App Store can't be opened (a simulator, a restricted device).
    static let website = URL(string: "https://www.freebuddhistaudio.com")!

    /// The app's own page, or the App Store's front page while the id isn't known.
    static func url(appId: String?) -> URL {
        guard let appId, !appId.isEmpty, let page = URL(string: "itms-apps://apps.apple.com/app/id\(appId)") else {
            return URL(string: "itms-apps://apps.apple.com")!
        }
        return page
    }
}
