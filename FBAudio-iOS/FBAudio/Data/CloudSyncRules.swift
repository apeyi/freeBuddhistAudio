import Foundation

/// iCloud sync of listening progress (SPEC "Listening progress: how it is saved"): the pure rules.
/// Each device merges what it holds with the iCloud copy; for one talk the most recent play wins.
/// iOS only: Android has no store of the listener's own to sync to.
enum CloudSyncRules {

    /// One talk's progress as it is kept in iCloud.
    struct Entry: Codable, Equatable {
        var catNum: String
        var title: String
        var speaker: String
        var imageUrl: String
        /// The place in the whole talk.
        var positionMs: Int64
        var trackIndex: Int
        /// The place inside that track: the resume point.
        var trackPositionMs: Int64
        var totalDurationSeconds: Int
        /// When it was last played, in milliseconds since 1970 (whole numbers, so every device
        /// reads back exactly what another wrote).
        var playedAtMs: Int64

        /// Played to within about the last minute.
        var finished: Bool {
            totalDurationSeconds > 0
                && positionMs >= Int64(totalDurationSeconds - TalkProgress.finishedWithinSeconds) * 1000
        }
    }

    /// As many talks as Recently listened keeps.
    static let maxEntries = 20

    /// The phone's list joined with the iCloud copy, newest first.
    /// `clearedAtMs`: when "Clear listening history" was last used on any device; plays from
    /// before then are dropped everywhere.
    static func merge(local: [Entry], cloud: [Entry], clearedAtMs: Int64?) -> [Entry] {
        var byTalk: [String: Entry] = [:]
        for entry in local + cloud {
            if let held = byTalk[entry.catNum] {
                byTalk[entry.catNum] = preferred(held, entry)
            } else {
                byTalk[entry.catNum] = entry
            }
        }
        let kept = byTalk.values.filter { entry in
            guard let clearedAtMs else { return true }
            return entry.playedAtMs > clearedAtMs
        }
        let sorted = kept.sorted { a, b in
            a.playedAtMs != b.playedAtMs ? a.playedAtMs > b.playedAtMs : a.catNum < b.catNum
        }
        return Array(sorted.prefix(maxEntries))
    }

    /// Which copy of one talk to keep: the most recent play; for the same moment the finished
    /// one, then the one further on. Never depends on which side a copy came from, so two
    /// devices always settle on the same answer.
    static func preferred(_ a: Entry, _ b: Entry) -> Entry {
        if a.playedAtMs != b.playedAtMs { return a.playedAtMs > b.playedAtMs ? a : b }
        if a.finished != b.finished { return a.finished ? a : b }
        if a.positionMs != b.positionMs { return a.positionMs > b.positionMs ? a : b }
        if a.trackPositionMs != b.trackPositionMs { return a.trackPositionMs > b.trackPositionMs ? a : b }
        if a.trackIndex != b.trackIndex { return a.trackIndex > b.trackIndex ? a : b }
        if a.totalDurationSeconds != b.totalDurationSeconds { return a.totalDurationSeconds > b.totalDurationSeconds ? a : b }
        if a.title != b.title { return a.title > b.title ? a : b }
        if a.speaker != b.speaker { return a.speaker > b.speaker ? a : b }
        return a.imageUrl >= b.imageUrl ? a : b
    }

    /// Where playback picks a synced talk up again: (track, milliseconds into it), or nil to
    /// start from the beginning (a finished talk).
    static func resumePoint(_ entry: Entry) -> (trackIndex: Int, positionMs: Int64)? {
        if entry.finished { return nil }
        if entry.trackPositionMs > 0 { return (max(entry.trackIndex, 0), entry.trackPositionMs) }
        // No place inside the track was recorded: on the first track it is the place in the talk.
        if entry.trackIndex <= 0 { return (0, max(entry.positionMs, 0)) }
        return (entry.trackIndex, 0)
    }

    // MARK: - To and from the phone's own list

    static func entry(_ recent: PersistenceManager.RecentlyListened, trackPositionMs: Int64) -> Entry {
        Entry(catNum: recent.catNum, title: recent.title, speaker: recent.speaker, imageUrl: recent.imageUrl,
              positionMs: recent.positionMs, trackIndex: recent.trackIndex,
              trackPositionMs: max(trackPositionMs, 0),
              totalDurationSeconds: recent.totalDurationSeconds,
              playedAtMs: Int64((recent.timestamp.timeIntervalSince1970 * 1000).rounded()))
    }

    static func recent(_ entry: Entry) -> PersistenceManager.RecentlyListened {
        PersistenceManager.RecentlyListened(
            catNum: entry.catNum, title: entry.title, speaker: entry.speaker, imageUrl: entry.imageUrl,
            positionMs: entry.positionMs, trackIndex: entry.trackIndex,
            totalDurationSeconds: entry.totalDurationSeconds,
            timestamp: Date(timeIntervalSince1970: Double(entry.playedAtMs) / 1000))
    }

    // MARK: - Stored form

    static func encode(_ entries: [Entry]) -> Data? {
        try? JSONEncoder().encode(entries)
    }

    /// Nothing stored, or something unreadable, is an empty list.
    static func decode(_ data: Data?) -> [Entry] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }
}
