import Foundation
import Combine

/// User settings shown on My FBA. Backed by UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard
    /// The old English only switch: only read, for someone updating (see `talkLanguages`).
    private static let englishOnlyKey = "english_only"
    private static let talkLanguagesKey = "talk_languages"
    private static let autoplayNextKey = "autoplay_next"
    private static let transcriptTextSizeKey = "transcript_text_size"
    private static let preferRemasteredKey = "prefer_remastered"
    static let wifiOnlyDownloadsKey = "wifi_only_downloads"
    private static let followedPodcastsKey = "followed_podcasts"

    /// Podcasts followed in this app (their slugs): their new episodes show first in Explore and on My FBA.
    @Published private(set) var followedPodcasts: Set<String> {
        didSet {
            defaults.set(followedPodcasts.sorted(), forKey: Self.followedPodcastsKey)
            CloudSync.shared.preferenceChanged(.followedPodcasts)
        }
    }

    /// The whole set at once: what iCloud holds (see `CloudSync`).
    func replaceFollowedPodcasts(_ slugs: Set<String>) { followedPodcasts = slugs }

    /// Sync with iCloud (default on): listening history and a few preferences are kept in the
    /// listener's own iCloud. See `CloudSync`.
    @Published var iCloudSync: Bool {
        didSet {
            defaults.set(iCloudSync, forKey: CloudSync.enabledKey)
            if iCloudSync { CloudSync.shared.start() }
        }
    }

    func setPodcastFollowed(_ slug: String, followed: Bool) {
        if followed { followedPodcasts.insert(slug) } else { followedPodcasts.remove(slug) }
    }

    /// Talk languages: ISO codes whose talks appear in the site lists and search
    /// (default English; empty = every language).
    @Published var talkLanguages: Set<String> {
        didSet {
            defaults.set(talkLanguages.sorted(), forKey: Self.talkLanguagesKey)
            CloudSync.shared.preferenceChanged(.talkLanguages)
        }
    }

    /// True while only English is ticked: menus and lists then hide entries marked as another language.
    var englishOnly: Bool { TalkLanguages.isEnglishOnly(talkLanguages) }

    /// Play the next talk automatically, 10 seconds after a talk ends (default off).
    @Published var autoplayNext: Bool {
        didSet {
            defaults.set(autoplayNext, forKey: Self.autoplayNextKey)
            CloudSync.shared.preferenceChanged(.autoplayNext)
        }
    }

    /// The transcript reader's text size: an index into `TranscriptText.textSizes`.
    @Published var transcriptTextSize: Int {
        didSet { defaults.set(transcriptTextSize, forKey: Self.transcriptTextSizeKey) }
    }

    /// Play the remastered version when a talk has one (default on).
    @Published var preferRemastered: Bool {
        didSet { defaults.set(preferRemastered, forKey: Self.preferRemasteredKey) }
    }

    /// Download over Wi-Fi only (default off): downloads wait for Wi-Fi.
    @Published var wifiOnlyDownloads: Bool {
        didSet { defaults.set(wifiOnlyDownloads, forKey: Self.wifiOnlyDownloadsKey) }
    }

    init() {
        wifiOnlyDownloads = defaults.bool(forKey: Self.wifiOnlyDownloadsKey)
        followedPodcasts = Set(defaults.stringArray(forKey: Self.followedPodcastsKey) ?? [])
        iCloudSync = defaults.object(forKey: CloudSync.enabledKey) as? Bool ?? true
        // Someone updating keeps what the old English only switch said.
        let storedLanguages = defaults.stringArray(forKey: Self.talkLanguagesKey)
        let legacyEnglishOnly = defaults.object(forKey: Self.englishOnlyKey) as? Bool
        talkLanguages = storedLanguages.map { Set($0) } ?? TalkLanguages.fromLegacy(legacyEnglishOnly)
        autoplayNext = defaults.bool(forKey: Self.autoplayNextKey)
        let storedSize = defaults.object(forKey: Self.transcriptTextSizeKey) as? Int ?? TranscriptText.defaultSize
        transcriptTextSize = min(max(storedSize, 0), TranscriptText.textSizes.count - 1)
        preferRemastered = defaults.object(forKey: Self.preferRemasteredKey) as? Bool ?? true
    }

    /// Per-talk override of the remastered/original choice; nil = follow the setting.
    func remasterChoice(_ catNum: String) -> Bool? {
        defaults.object(forKey: "remaster_\(catNum)") as? Bool
    }

    func setRemasterChoice(_ catNum: String, useRemaster: Bool) {
        defaults.set(useRemaster, forKey: "remaster_\(catNum)")
        CloudSync.shared.remasterChoiceChanged(catNum, useRemaster: useRemaster)
    }

    /// Resolved choice for a talk: explicit per-talk choice, else the global default.
    func useRemaster(_ catNum: String) -> Bool {
        remasterChoice(catNum) ?? preferRemastered
    }
}
