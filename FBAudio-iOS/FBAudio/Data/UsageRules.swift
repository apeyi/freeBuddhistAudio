import Foundation

/// One anonymous count waiting to be sent to `POST /usage`. `at` is local time with its UTC offset.
struct QueuedUsage: Codable, Equatable {
    var id: String
    var kind: String
    var at: String
    var catNum: String?
}

/// The rules for FBA's anonymous usage counts (installs, phones in use each month, plays).
/// Nothing here identifies a phone or a person. Pure; unit-tested in `UsageRulesTests`.
/// Mirrors Android's `UsageRules`.
enum UsageRules {
    static let install = "install"
    static let activeMonth = "activeMonth"
    static let play = "play"

    /// A talk counts as played once it has been listened to for this long.
    static let playThresholdSeconds: TimeInterval = 30
    /// The server takes at most this many events per request.
    static let batchSize = 100
    /// The server ignores events older than this, so they are not worth keeping.
    static let maxAgeDays = 60
    /// Upper bound on what a phone that never gets online keeps.
    static let maxQueue = 500
    /// How many talks to remember as already counted.
    static let maxCounted = 300

    /// The phone's own calendar month, e.g. "2026-12".
    static func monthKey(_ now: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month], from: now)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    /// `at` as the server wants it: local time with the UTC offset, to the second.
    static func timestamp(_ now: Date, timeZone: TimeZone = .current) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        return formatter.string(from: now)
    }

    static func date(fromTimestamp at: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: at)
    }

    /// What to send when the app is opened: `install` once ever (with `activeMonth`),
    /// then `activeMonth` on the first launch of each calendar month.
    static func launchKinds(installSent: Bool, lastMonthSent: String?, thisMonth: String) -> [String] {
        var kinds: [String] = []
        if !installSent { kinds.append(install) }
        if !installSent || lastMonthSent != thisMonth { kinds.append(activeMonth) }
        return kinds
    }

    /// Drops events too old for the server to count, and the oldest ones beyond `maxQueue`.
    static func prune(_ queue: [QueuedUsage], now: Date) -> [QueuedUsage] {
        let cutoff = now.addingTimeInterval(-Double(maxAgeDays) * 86_400)
        let fresh = queue.filter { event in
            guard let at = date(fromTimestamp: event.at) else { return false }
            return at >= cutoff
        }
        return Array(fresh.suffix(maxQueue))
    }

    /// Whether a sent batch leaves the queue. Any 2xx was received (unusable events are
    /// skipped server-side); a 400 means the batch itself is malformed and will never be
    /// accepted. Everything else (429, 5xx, not live yet) is tried again later.
    static func dropAfter(httpStatus: Int) -> Bool {
        (200...299).contains(httpStatus) || httpStatus == 400
    }

    /// Remembers `catNum` as counted, forgetting the oldest beyond `maxCounted`.
    static func rememberCounted(_ counted: [String], _ catNum: String) -> [String] {
        Array((counted.filter { $0 != catNum } + [catNum]).suffix(maxCounted))
    }
}

/// Decides when a talk counts as a play: after `UsageRules.playThresholdSeconds` of actual
/// listening. Pausing and resuming carry on the same count; switching talk starts again.
/// Whether the talk was already counted is the caller's memory (it outlives the app).
struct PlayCounter {
    var threshold: TimeInterval = UsageRules.playThresholdSeconds
    private var catNum: String?
    private var seconds: TimeInterval = 0

    init(threshold: TimeInterval = UsageRules.playThresholdSeconds) { self.threshold = threshold }

    /// Adds listening time. True exactly when this talk should now be counted.
    mutating func listened(catNum: String, elapsed: TimeInterval, alreadyCounted: Bool) -> Bool {
        if catNum != self.catNum { self.catNum = catNum; seconds = 0 }
        guard elapsed > 0 else { return false }
        let before = seconds
        seconds += elapsed
        return !alreadyCounted && before < threshold && seconds >= threshold
    }

    /// The talk ended; listening to it again is a new play.
    mutating func finished(catNum: String) {
        if catNum == self.catNum { seconds = 0 }
    }
}
