import Foundation

/// Keeps listening progress and a few preferences in the listener's own iCloud (the key-value
/// store), so they survive deleting the app and follow the listener to their other Apple
/// devices, signed in to FBA or not (SPEC "Listening progress: how it is saved").
///
/// Synced: Recently listened with each talk's place, and the preferences Talk languages,
/// "Play the next talk automatically", the podcasts followed in the app and the remastered or
/// original choice per talk. Not synced: downloads, Wi-Fi only downloads, the reader's text size.
///
/// Needs the iCloud key-value entitlement (`FeatureFlags.iCloudSync`); without it the store
/// only keeps a copy on the phone and nothing here does any harm. Rules in `CloudSyncRules`.
@MainActor
final class CloudSync {
    static let shared = CloudSync()

    /// Listening history changed in a way a screen may want to show (iCloud brought something in).
    static let historyChangedNotification = Notification.Name("fba.cloudHistoryChanged")

    static let enabledKey = "icloud_sync"
    private static let historyKey = "history_v1"
    private static let clearedAtKey = "history_cleared_at_ms"
    private static let talkLanguagesKey = "pref_talk_languages"
    private static let autoplayNextKey = "pref_autoplay_next"
    private static let followedPodcastsKey = "pref_followed_podcasts"
    private static let remasterChoicesKey = "pref_remaster_choices"
    private static let remasterPrefix = "remaster_"
    /// The phone's own keys for the synced preferences (see `AppSettings`): a value is only
    /// sent to iCloud once the listener has actually chosen it on this phone.
    private static let localTalkLanguagesKey = "talk_languages"
    private static let localAutoplayNextKey = "autoplay_next"
    private static let localFollowedPodcastsKey = "followed_podcasts"

    /// iCloud is written at most this often while a talk plays.
    private static let historyInterval: TimeInterval = 30

    private let store = NSUbiquitousKeyValueStore.default
    private let defaults = UserDefaults.standard
    private var observer: NSObjectProtocol?
    private var pendingHistorySync: DispatchWorkItem?
    private var applyingPreferences = false

    /// Settings > Sync with iCloud (default on).
    var isEnabled: Bool {
        FeatureFlags.iCloudSync && (defaults.object(forKey: Self.enabledKey) as? Bool ?? true)
    }

    // MARK: - Lifecycle

    /// At launch, when the app comes to the front, and when the switch is turned on.
    func start() {
        guard FeatureFlags.iCloudSync else { return }
        if observer == nil {
            // Whatever the reason (another device wrote, the first download arrived, a write was
            // turned down), the answer is the same: merge again.
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
            ) { _ in
                Task { @MainActor in CloudSync.shared.syncAll() }
            }
        }
        guard isEnabled else { return }
        store.synchronize()
        syncAll()
    }

    /// The app is leaving the screen: write what is waiting.
    func flush() {
        guard pendingHistorySync != nil else { return }
        pendingHistorySync?.cancel()
        pendingHistorySync = nil
        syncHistory()
        store.synchronize()
    }

    private func syncAll() {
        guard isEnabled else { return }
        syncHistory()
        pullPreferences()
    }

    // MARK: - Listening history

    /// Recently listened was saved on this phone. Safe to call from anywhere.
    nonisolated static func historyChanged() {
        Task { @MainActor in shared.scheduleHistorySync() }
    }

    private func scheduleHistorySync() {
        guard isEnabled, pendingHistorySync == nil else { return }
        let work = DispatchWorkItem {
            Task { @MainActor in
                CloudSync.shared.pendingHistorySync = nil
                CloudSync.shared.syncHistory()
            }
        }
        pendingHistorySync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.historyInterval, execute: work)
    }

    /// Merge the phone's list with the iCloud copy and bring both up to date.
    private func syncHistory() {
        guard isEnabled else { return }
        let persistence = PersistenceManager.shared
        let local = persistence.getRecentlyListened().map {
            CloudSyncRules.entry($0, trackPositionMs: persistence.getLastPosition($0.catNum))
        }
        let cloud = CloudSyncRules.decode(store.data(forKey: Self.historyKey))
        let clearedAt = store.longLong(forKey: Self.clearedAtKey)
        let merged = CloudSyncRules.merge(local: local, cloud: cloud, clearedAtMs: clearedAt > 0 ? clearedAt : nil)

        if merged != local {
            var held: [String: CloudSyncRules.Entry] = [:]
            for entry in local { held[entry.catNum] = entry }
            persistence.replaceRecentlyListened(merged.map(CloudSyncRules.recent), fromCloud: true)
            // Talks iCloud knew better: playback picks them up where the other device left them.
            for entry in merged where held[entry.catNum] != entry {
                if let point = CloudSyncRules.resumePoint(entry) {
                    persistence.setResumePoint(entry.catNum, trackIndex: point.trackIndex, positionMs: point.positionMs)
                } else {
                    persistence.clearResumePoint(entry.catNum)
                }
            }
            // Talks cleared on another device lose their place here too.
            let kept = Set(merged.map(\.catNum))
            for entry in local where !kept.contains(entry.catNum) {
                persistence.clearResumePoint(entry.catNum)
            }
            NotificationCenter.default.post(name: Self.historyChangedNotification, object: nil)
        }
        if merged != cloud, let data = CloudSyncRules.encode(merged) {
            store.set(data, forKey: Self.historyKey)
        }
    }

    /// Clear listening history: the iCloud copy goes, and the other devices drop what they
    /// hold from before now when they next sync. Works with the switch off too, since "clear"
    /// promises the iCloud copy is gone.
    func clearHistory() {
        guard FeatureFlags.iCloudSync else { return }
        pendingHistorySync?.cancel()
        pendingHistorySync = nil
        store.set(Int64((Date().timeIntervalSince1970 * 1000).rounded()), forKey: Self.clearedAtKey)
        store.removeObject(forKey: Self.historyKey)
        store.synchronize()
    }

    // MARK: - Preferences

    enum Preference { case talkLanguages, autoplayNext, followedPodcasts }

    /// A synced preference was changed on this phone: iCloud takes this phone's value.
    func preferenceChanged(_ preference: Preference) {
        guard isEnabled, !applyingPreferences else { return }
        let settings = AppSettings.shared
        switch preference {
        case .talkLanguages: store.set(settings.talkLanguages.sorted(), forKey: Self.talkLanguagesKey)
        case .autoplayNext: store.set(settings.autoplayNext, forKey: Self.autoplayNextKey)
        case .followedPodcasts: store.set(settings.followedPodcasts.sorted(), forKey: Self.followedPodcastsKey)
        }
    }

    /// The remastered or original choice for one talk was made on this phone.
    func remasterChoiceChanged(_ catNum: String, useRemaster: Bool) {
        guard isEnabled, !applyingPreferences else { return }
        var choices = store.dictionary(forKey: Self.remasterChoicesKey) as? [String: Bool] ?? [:]
        choices[catNum] = useRemaster
        store.set(choices, forKey: Self.remasterChoicesKey)
    }

    /// What iCloud holds wins. A preference iCloud does not hold yet is sent only if the
    /// listener has chosen it on this phone, so a fresh install never overwrites their
    /// choices with the defaults.
    private func pullPreferences() {
        let settings = AppSettings.shared
        applyingPreferences = true
        defer { applyingPreferences = false }

        if let codes = store.array(forKey: Self.talkLanguagesKey) as? [String] {
            if Set(codes) != settings.talkLanguages { settings.talkLanguages = Set(codes) }
        } else if defaults.object(forKey: Self.localTalkLanguagesKey) != nil {
            store.set(settings.talkLanguages.sorted(), forKey: Self.talkLanguagesKey)
        }

        if let autoplay = store.object(forKey: Self.autoplayNextKey) as? Bool {
            if autoplay != settings.autoplayNext { settings.autoplayNext = autoplay }
        } else if defaults.object(forKey: Self.localAutoplayNextKey) != nil {
            store.set(settings.autoplayNext, forKey: Self.autoplayNextKey)
        }

        if let slugs = store.array(forKey: Self.followedPodcastsKey) as? [String] {
            if Set(slugs) != settings.followedPodcasts { settings.replaceFollowedPodcasts(Set(slugs)) }
        } else if defaults.object(forKey: Self.localFollowedPodcastsKey) != nil {
            store.set(settings.followedPodcasts.sorted(), forKey: Self.followedPodcastsKey)
        }

        // Remastered or original, per talk: iCloud's choices come in, this phone's own are added.
        let cloudChoices = store.dictionary(forKey: Self.remasterChoicesKey) as? [String: Bool] ?? [:]
        var all = cloudChoices
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(Self.remasterPrefix) {
            let catNum = String(key.dropFirst(Self.remasterPrefix.count))
            if let choice = value as? Bool, all[catNum] == nil { all[catNum] = choice }
        }
        for (catNum, choice) in cloudChoices where settings.remasterChoice(catNum) != choice {
            settings.setRemasterChoice(catNum, useRemaster: choice)
        }
        if all != cloudChoices { store.set(all, forKey: Self.remasterChoicesKey) }
    }
}
