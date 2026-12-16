import Foundation
import UIKit

/// What happens when a talk finishes: works out the next talk (`UpNextRules.pick`), offers it
/// through `offer` (the Up next sheet) and, with "Play the next talk automatically" on, starts it
/// after a 10 second countdown. Owned by `AudioPlayer`, so the next talk also starts with the
/// screen locked. Mirrors Android `UpNextController`.
@MainActor
final class UpNextController: ObservableObject {
    struct Offer: Identifiable, Equatable {
        let endedCatNum: String
        let next: SearchResult
        let more: [SearchResult]
        /// Seconds until `next` starts by itself; nil when it will not.
        var secondsLeft: Int?
        let showSupport: Bool
        /// The talk that finished was a remastered one: the sheet keeps its gold.
        let remastered: Bool

        var id: String { endedCatNum }
    }

    /// The Up next offer after a talk finishes (nil when there is none).
    @Published private(set) var offer: Offer?

    /// The player that owns this controller and starts the next talk.
    weak var player: AudioPlayer?

    private let defaults = UserDefaults.standard
    private static let finishedKey = "up_next_finished_count"
    private static let supportTappedKey = "up_next_support_tapped_at"
    /// A countdown that ends this many seconds late was held up while iOS had the app
    /// suspended: starting a talk by itself that long afterwards would only startle.
    private static let staleAfterSeconds: TimeInterval = 5

    private var task: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    /// The last track of `talk` has finished. `sleeping`: the sleep timer was set to
    /// "End of this talk", which means stop here.
    func talkEnded(_ talk: Talk, sleeping: Bool) {
        // Up next is about talks; a podcast episode has no series or related talks to offer.
        if PodcastRules.isEpisode(talk.catNum) { return }
        task?.cancel()
        beginBackgroundTime()
        task = Task { [weak self] in
            guard let self else { return }
            await self.offerNext(after: talk, sleeping: sleeping)
        }
    }

    /// "Play now".
    func playNow() {
        guard let next = offer?.next else { return }
        task?.cancel()
        beginBackgroundTime()
        task = Task { [weak self] in
            guard let self else { return }
            await self.start(next.catNum)
        }
    }

    /// "Not now", a swipe down, or something else started playing.
    func dismiss() {
        task?.cancel()
        task = nil
        if offer != nil { offer = nil }
        endBackgroundTime()
    }

    /// The listener tapped Support: leave them be for a few days.
    func supportTapped() {
        defaults.set(Date().timeIntervalSince1970, forKey: Self.supportTappedKey)
    }

    private func offerNext(after talk: Talk, sleeping: Bool) async {
        let catNum = talk.catNum
        var series: [SearchResult] = []
        let href = talk.seriesHref.trimmingCharacters(in: .whitespaces)
        if !href.isEmpty {
            let page = try? await ContentRepository.shared.getPage(.series(Self.seriesPath(href)), page: 1)
            series = page?.items ?? []
        }
        let related = await TalkRepository.shared.getRelatedTalks(catNum)
        // Dismissed, or something else was played, while the lists loaded.
        if Task.isCancelled { return }
        guard let pick = UpNextRules.pick(current: catNum, series: series, related: related) else {
            endBackgroundTime()
            return
        }

        let finished = defaults.integer(forKey: Self.finishedKey) + 1
        defaults.set(finished, forKey: Self.finishedKey)
        let lastTapMs = Int64(defaults.double(forKey: Self.supportTappedKey) * 1000)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let counting = AppSettings.shared.autoplayNext && !sleeping
        offer = Offer(
            endedCatNum: catNum,
            next: pick.next,
            more: pick.more,
            secondsLeft: counting ? UpNextRules.countdownSeconds : nil,
            showSupport: UpNextRules.showSupport(finishedCount: finished, lastSupportTapMs: lastTapMs, nowMs: nowMs),
            remastered: talk.hasRemaster
        )
        guard counting else {
            endBackgroundTime()
            return
        }

        var left = UpNextRules.countdownSeconds
        let deadline = Date().addingTimeInterval(TimeInterval(left))
        while left > 0 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            left -= 1
            offer?.secondsLeft = left
        }
        if Date().timeIntervalSince(deadline) > Self.staleAfterSeconds {
            // The offer stays; the listener can still choose Play now.
            offer?.secondsLeft = nil
            endBackgroundTime()
            return
        }
        await start(pick.next.catNum)
    }

    /// Starts `catNum` from its resume point.
    private func start(_ catNum: String) async {
        let talk = await TalkRepository.shared.getTalkDetailForPlayback(catNum)
        if Task.isCancelled { return }
        if let talk, let player {
            // Playing clears the offer (see `AudioPlayer.playTalk`).
            player.playTalk(talk)
        }
        offer = nil
        endBackgroundTime()
    }

    /// Series links are hrefs; the series page is cached under its site path.
    private static func seriesPath(_ href: String) -> String {
        let site = "https://www.freebuddhistaudio.com"
        return href.hasPrefix(site) ? String(href.dropFirst(site.count)) : href
    }

    // MARK: - Background time

    /// With the screen locked iOS suspends the app soon after the audio stops. This asks for
    /// the short while needed to work out the next talk and count down to it.
    private func beginBackgroundTime() {
        endBackgroundTime()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "UpNext") { [weak self] in
            Task { @MainActor in self?.endBackgroundTime() }
        }
    }

    private func endBackgroundTime() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
