import Foundation

/// Simple file-based persistence for talk cache and recently listened.
class PersistenceManager {
    static let shared = PersistenceManager()

    private let defaults = UserDefaults.standard
    private let fileManager = FileManager.default

    private let cacheDir: URL
    /// The same folder as `DownloadManager`'s audio.
    private let downloadsDir: URL

    /// The folders are given only by the tests.
    init(caches: URL? = nil, documents: URL? = nil) {
        cacheDir = (caches ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0])
            .appendingPathComponent("talks")
        downloadsDir = (documents ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0])
            .appendingPathComponent("downloads")
        try? fileManager.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        keepDetailsOfOlderDownloads() // before the prune, which would delete them
        pruneTalkCache()
        pruneStalePlaybackKeys()
    }

    // MARK: - Talk Cache

    // Sanitized: catNums can arrive from deep links, and raw values would be
    // interpreted as path components.
    private func safeName(_ catNum: String) -> String {
        catNum.replacing(/[^a-zA-Z0-9_-]/, with: "")
    }

    private func cacheUrl(_ catNum: String) -> URL {
        cacheDir.appendingPathComponent("\(safeName(catNum)).json")
    }

    private func downloadDetailsUrl(_ catNum: String) -> URL {
        downloadsDir.appendingPathComponent(DownloadRules.detailsFileName(safeName(catNum)))
    }

    /// Cache under the REQUESTED catNum, not the one in the response — any
    /// casing/format difference between them made every lookup a cache miss.
    func cacheTalk(_ talk: Talk, key: String) {
        guard let data = try? JSONEncoder().encode(talk) else { return }
        try? data.write(to: cacheUrl(key))
        let kept = downloadDetailsUrl(key)
        if fileManager.fileExists(atPath: kept.path) { try? data.write(to: kept, options: .atomic) }
    }

    /// Keep a downloaded talk's details next to its audio. iOS may empty the cache whenever
    /// storage runs low, and without the details a downloaded talk can't be opened offline.
    /// `DownloadManager` deletes them together with the audio.
    func keepDetailsWithDownload(_ talk: Talk) {
        guard let data = try? JSONEncoder().encode(talk) else { return }
        try? data.write(to: downloadDetailsUrl(talk.catNum), options: .atomic)
    }

    func getCachedTalk(_ catNum: String) -> Talk? {
        for url in [cacheUrl(catNum), downloadDetailsUrl(catNum)] {
            if let data = try? Data(contentsOf: url), let talk = try? JSONDecoder().decode(Talk.self, from: data) {
                return talk
            }
        }
        return nil
    }

    private func keepDetailsOfOlderDownloads() {
        let downloads = (try? fileManager.contentsOfDirectory(atPath: downloadsDir.path)) ?? []
        guard !downloads.isEmpty else { return }
        let cached = (try? fileManager.contentsOfDirectory(atPath: cacheDir.path)) ?? []
        for name in DownloadRules.missingDetails(downloadFiles: downloads, cacheFiles: cached) {
            try? fileManager.copyItem(at: cacheUrl(name), to: downloadDetailsUrl(name))
        }
    }

    /// Drop cached talk files older than 30 days (mirrors Android's prune).
    private func pruneTalkCache() {
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600)
        guard let files = try? fileManager.contentsOfDirectory(
            at: cacheDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < cutoff {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    // MARK: - Recently Listened

    struct RecentlyListened: Codable, Identifiable {
        let catNum: String
        let title: String
        let speaker: String
        let imageUrl: String
        var positionMs: Int64
        var trackIndex: Int
        var totalDurationSeconds: Int
        var timestamp: Date

        var id: String { catNum }
    }

    private let recentlyListenedKey = "recently_listened"
    private let maxRecentlyListened = 20

    func getRecentlyListened() -> [RecentlyListened] {
        guard let data = defaults.data(forKey: recentlyListenedKey) else { return [] }
        return (try? JSONDecoder().decode([RecentlyListened].self, from: data)) ?? []
    }

    /// Overwrite the whole list (used by the account history sync).
    /// `fromCloud`: the list is what the iCloud sync just merged, so it needs no sync of its own.
    func replaceRecentlyListened(_ list: [RecentlyListened], fromCloud: Bool = false) {
        let trimmed = Array(list.prefix(maxRecentlyListened))
        if let data = try? JSONEncoder().encode(trimmed) {
            defaults.set(data, forKey: recentlyListenedKey)
        }
        if !fromCloud { CloudSync.historyChanged() }
    }

    /// A resume point that came from another device through iCloud.
    func setResumePoint(_ catNum: String, trackIndex: Int, positionMs: Int64) {
        defaults.set(positionMs, forKey: "last_position_\(catNum)")
        defaults.set(trackIndex, forKey: "last_track_index_\(catNum)")
    }

    /// False once a talk is finished: there is nothing to continue.
    func hasResumePoint(_ catNum: String) -> Bool { defaults.object(forKey: "last_position_\(catNum)") != nil }

    func clearResumePoint(_ catNum: String) {
        for prefix in ["last_position_", "last_track_index_"] { defaults.removeObject(forKey: prefix + catNum) }
    }

    func updateRecentlyListened(_ entry: RecentlyListened) {
        var list = getRecentlyListened()
        list.removeAll { $0.catNum == entry.catNum }
        list.insert(entry, at: 0)
        if list.count > maxRecentlyListened {
            list = Array(list.prefix(maxRecentlyListened))
        }
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: recentlyListenedKey)
        }
        CloudSync.historyChanged()
    }

    /// Mark a talk finished (Continue listening swipe): it leaves the list; its resume point goes.
    func markFinished(_ catNum: String) {
        var list = getRecentlyListened()
        guard let i = list.firstIndex(where: { $0.catNum == catNum }) else { return }
        list[i].positionMs = Int64(list[i].totalDurationSeconds) * 1000
        replaceRecentlyListened(list)
        for prefix in ["last_position_", "last_track_index_"] { defaults.removeObject(forKey: prefix + catNum) }
    }

    /// Clear listening history: the list and every resume point on this phone.
    func clearRecentlyListened() {
        defaults.removeObject(forKey: recentlyListenedKey)
        clearLastCatNum()
        let prefixes = ["last_position_", "last_track_index_", "last_duration_"]
        for key in defaults.dictionaryRepresentation().keys where prefixes.contains(where: key.hasPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Playback State

    func savePlaybackState(catNum: String, position: Int64, trackIndex: Int, duration: Int64) {
        defaults.set(catNum, forKey: "last_cat_num")
        defaults.set(position, forKey: "last_position_\(catNum)")
        defaults.set(trackIndex, forKey: "last_track_index_\(catNum)")
        defaults.set(duration, forKey: "last_duration_\(catNum)")
    }

    func getLastCatNum() -> String? {
        defaults.string(forKey: "last_cat_num")
    }

    func clearLastCatNum() {
        defaults.removeObject(forKey: "last_cat_num")
    }

    func getLastPosition(_ catNum: String) -> Int64 {
        Int64(defaults.integer(forKey: "last_position_\(catNum)"))
    }

    func getLastTrackIndex(_ catNum: String) -> Int {
        defaults.integer(forKey: "last_track_index_\(catNum)")
    }

    func getLastDuration(_ catNum: String) -> Int64 {
        Int64(defaults.integer(forKey: "last_duration_\(catNum)"))
    }

    /// Per-talk playback keys (last_position_X etc.) otherwise accumulate in
    /// UserDefaults forever. Resume positions only matter for recently played
    /// talks, so drop keys for anything that has fallen out of the recent list.
    private func pruneStalePlaybackKeys() {
        let keep = Set(getRecentlyListened().map(\.catNum) + [getLastCatNum()].compactMap { $0 })
        let prefixes = ["last_position_", "last_track_index_", "last_duration_"]
        for key in defaults.dictionaryRepresentation().keys {
            for prefix in prefixes where key.hasPrefix(prefix) {
                let catNum = String(key.dropFirst(prefix.count))
                if !keep.contains(catNum) {
                    defaults.removeObject(forKey: key)
                }
            }
        }
    }

    // MARK: - Playback Speed

    var playbackSpeed: Float {
        get { defaults.float(forKey: "playback_speed").nonZero ?? 1.0 }
        set { defaults.set(newValue, forKey: "playback_speed") }
    }
}

private extension Float {
    var nonZero: Float? { self == 0 ? nil : self }
}
