import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

@MainActor
class AudioPlayer: ObservableObject {
    static let shared = AudioPlayer()

    @Published var currentTalk: Talk?
    @Published var isPlaying = false
    @Published var currentPosition: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var currentTrackIndex = 0
    @Published var playbackSpeed: Float = 1.0
    @Published var isVisible = false
    /// Something has played since the app opened. Until then the Now Playing bar shows the
    /// restored talk as "Continue listening · N min left" (parity with Android).
    @Published var playedThisSession = false

    /// The talk lists mark as current ("Playing"): only once something has played this session,
    /// not the restored talk waiting in the bar as "Continue listening".
    var activeCatNum: String? { playedThisSession ? currentTalk?.catNum : nil }
    /// Where playback was started ("Home", "Search", ...), shown as "Playing from" in the player.
    @Published var playingFrom = ""
    /// The tab to return to from "Playing from".
    @Published var playingFromTab: Int?
    /// The section the listener is in; recorded into `playingFrom` when playback starts.
    var section: (label: String, tab: Int?) = ("", nil)

    // MARK: Sleep timer (SPEC "Sleep timer sheet")
    @Published private(set) var sleepOption: SleepOption = .off
    private var sleepEndsAt: Date?
    private var sleepTimer: Timer?
    @Published var showDeleteDownloadPrompt = false
    /// The finished talk the prompt is about: by the time it is answered the next talk may be playing.
    private var deletePromptCatNum: String?
    /// A play button was tapped but the talk couldn't be fetched.
    @Published var showLoadFailed = false
    /// The listener paused: a reconnect must then load the talk without starting it.
    private var pausedByListener = false
    /// The last track has played to its end: play starts the talk again.
    private var reachedEnd = false
    /// The Up next offer and countdown after a talk finishes (SPEC "Up next (talk finished)").
    let upNext = UpNextController()
    @Published var playbackError: String?
    @Published var isReconnecting = false
    @Published var isBuffering = false
    /// Remastered version selected (only meaningful when the talk has one).
    @Published var useRemaster = false
    /// Playing from a download, so the version can't be switched.
    @Published var versionLocked = false

    private var player: AVPlayer?
    /// Listening time for FBA's anonymous play count: the last tick while playing, and
    /// the seconds not yet handed to `UsageTracker`.
    private var listenTick: Date?
    private var listenedUnsent: TimeInterval = 0
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var rateObserver: NSKeyValueObservation?
    private var itemEndObserver: NSObjectProtocol?
    private var itemFailedObserver: NSObjectProtocol?
    private let persistence = PersistenceManager.shared
    private let downloadManager = DownloadManager.shared
    private var lastSaveTime: Date = .distantPast
    private var lastCheckpointTime: Date = .distantPast
    private var autoRetryCount = 0
    /// Where the last playback error happened; the retries come back once playback is past it.
    private var failedAt: TimeInterval = 0
    // Pending delayed auto-retry — must be cancellable, or a stale retry fires
    // into a different (healthy) playback started in the meantime.
    private var retryWorkItem: DispatchWorkItem?

    // Cached Lock Screen / Control Center artwork, keyed by the image URL it was loaded from
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var nowPlayingArtworkUrl: String?

    init() {
        playbackSpeed = persistence.playbackSpeed
        setupAudioSession()
        setupInterruptionHandling()
        setupRemoteCommands()
        restoreLastPlayback()
        upNext.player = self
    }

    private func setupAudioSession() {
        do {
            // Category only — do NOT activate here. Activating at app launch
            // silences other apps' audio before the user has pressed play.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        } catch {
            print("Audio session setup failed: \(error)")
        }
    }

    /// Activate the session right before playback starts.
    private func activateSession() {
        // One voice at a time: a talk starting to play pauses Read aloud.
        ReadAloud.shared.pause()
        ReadAloud.shared.releaseRemoteControls()
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Pause on interruptions (phone call, Siri, alarm) and resume when the
    /// system says we should; pause when headphones are unplugged.
    private func setupInterruptionHandling() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.pause()
                    ReadAloud.shared.interruptionBegan()
                case .ended:
                    let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume)
                    // Whichever was sounding carries on: Read aloud if it was reading, else the talk.
                    let wasReading = ReadAloud.shared.interruptionEnded(shouldResume: shouldResume)
                    if shouldResume && !wasReading {
                        self.play()
                    }
                @unknown default:
                    break
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                self?.pause() // headphones unplugged — don't blast the speaker
                ReadAloud.shared.pause()
            }
        }
    }

    // MARK: - Playback

    /// Fetch a talk and play it, saying so when it can't be loaded.
    func playTalk(catNum: String) async {
        guard let talk = await TalkRepository.shared.getTalkDetailForPlayback(catNum) else {
            showLoadFailed = true
            return
        }
        playTalk(talk)
    }

    func playTalk(_ talk: Talk, fromTrackIndex: Int? = nil) {
        pausedByListener = false
        reachedEnd = false
        // Resume point: the position saved on the FBA account (website or another
        // device) always wins when logged in — the app keeps it current by posting
        // its own checkpoints; otherwise the local position.
        var localTrackIndex = persistence.getLastTrackIndex(talk.catNum)
        var savedPos = persistence.getLastPosition(talk.catNum)
        if let cp = talk.checkpoint,
           let cpIndex = talk.tracks.firstIndex(where: { $0.trackId == cp.trackId }) {
            localTrackIndex = cpIndex
            savedPos = Int64(cp.timeSeconds) * 1000
        }
        let savedTrackIndex = fromTrackIndex ?? localTrackIndex
        let trackIndex = savedTrackIndex < talk.tracks.count ? savedTrackIndex : 0

        // Anything playing again (the next talk, or a replay) closes the Up next offer.
        upNext.dismiss()
        currentTalk = talk
        currentTrackIndex = trackIndex
        isVisible = true
        playbackError = nil
        autoRetryCount = 0
        useRemaster = talk.hasRemaster && AppSettings.shared.useRemaster(talk.catNum)
        versionLocked = downloadManager.trackFileUrl(catNum: talk.catNum, trackIndex: 0) != nil
        playingFrom = section.label
        playingFromTab = section.tab
        // Mirror the website's history so web and app listening stay in step.
        Task { await HistoryRepository.shared.recordStreamStart(talk.catNum) }
        listenTick = nil
        listenedUnsent = 0

        // Set duration from metadata immediately (player will update when ready)
        let metaDuration = talk.tracks[safe: trackIndex]?.durationSeconds ?? talk.durationSeconds
        if metaDuration > 0 {
            duration = TimeInterval(metaDuration)
        }

        let url = audioUrl(for: talk, trackIndex: trackIndex)
        guard let url else { return }

        setupPlayer(url: url)

        let startPos: TimeInterval
        if fromTrackIndex == nil && savedPos > 10_000 {
            startPos = TimeInterval(max(savedPos - 10_000, 0)) / 1000
            player?.seek(to: CMTime(seconds: startPos, preferredTimescale: 600))
        } else {
            startPos = 0
        }
        // Track the intended position immediately — if the item fails before the
        // first time-observer tick, a retry must resume HERE, not at whatever
        // stale position the previous track left behind.
        currentPosition = startPos

        activateSession()
        player?.play()
        player?.rate = playbackSpeed
        // Playing now, so the bar shows the speaker, not "Continue listening", and lists mark
        // the talk as "Playing".
        playedThisSession = true
        updateNowPlayingInfo()
    }

    func playTrackByIndex(_ index: Int) {
        guard let talk = currentTalk, index < talk.tracks.count else { return }
        upNext.dismiss()
        pausedByListener = false
        reachedEnd = false
        currentTrackIndex = index
        autoRetryCount = 0

        let metaDuration = talk.tracks[safe: index]?.durationSeconds ?? talk.durationSeconds
        if metaDuration > 0 {
            duration = TimeInterval(metaDuration)
        }

        let url = audioUrl(for: talk, trackIndex: index)
        guard let url else { return }

        // Check for saved position on this track
        let savedTrackIndex = persistence.getLastTrackIndex(talk.catNum)
        let savedPos = persistence.getLastPosition(talk.catNum)

        setupPlayer(url: url)

        let startPos: TimeInterval
        if savedTrackIndex == index && savedPos > 10_000 {
            startPos = TimeInterval(max(savedPos - 10_000, 0)) / 1000
            player?.seek(to: CMTime(seconds: startPos, preferredTimescale: 600))
        } else {
            startPos = 0
        }
        currentPosition = startPos

        activateSession()
        player?.play()
        player?.rate = playbackSpeed
        // Started from a page or a track row, not only from the bar's own play button: the bar
        // shows the speaker from now on, and lists mark the talk as "Playing".
        playedThisSession = true
        updateNowPlayingInfo()
    }

    private func audioUrl(for talk: Talk, trackIndex: Int) -> URL? {
        // Prefer downloaded file
        if let localUrl = downloadManager.trackFileUrl(catNum: talk.catNum, trackIndex: trackIndex) {
            return localUrl
        }
        // Stream — remastered version when chosen and available
        let track = talk.tracks[safe: trackIndex]
        let urlString: String
        if let track {
            urlString = (useRemaster && track.hasRemaster) ? track.remasterAudioUrl : track.audioUrl
        } else {
            urlString = talk.audioUrl
        }
        return URL(string: urlString)
    }

    /// Switch between the remastered and original recording of the current talk,
    /// keeping the current chapter and position (clamped — the versions differ by
    /// a few seconds). Remembered per talk.
    func setUseRemaster(_ value: Bool) {
        guard let talk = currentTalk, talk.hasRemaster, !versionLocked, value != useRemaster else { return }
        AppSettings.shared.setRemasterChoice(talk.catNum, useRemaster: value)
        useRemaster = value
        let wasPlaying = isPlaying
        let track = talk.tracks[safe: currentTrackIndex]
        let newDurationMs: Int64? = {
            guard let track else { return nil }
            let secs = value ? track.remasterDurationSeconds : track.durationSeconds
            return secs > 0 ? Int64(secs) * 1000 : nil
        }()
        let resumeMs = PlaybackMath.clampPosition(positionMs: Int64(currentPosition * 1000), newDurationMs: newDurationMs)
        guard let url = audioUrl(for: talk, trackIndex: currentTrackIndex) else { return }
        setupPlayer(url: url)
        currentPosition = Double(resumeMs) / 1000
        if resumeMs > 0 {
            player?.seek(to: CMTime(seconds: currentPosition, preferredTimescale: 600))
        }
        if wasPlaying {
            activateSession()
            player?.play()
            player?.rate = playbackSpeed
        }
        updateNowPlayingInfo()
    }

    private func setupPlayer(url: URL) {
        cleanupPlayer()

        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        // Not `rate`: setting that starts playback.
        player?.defaultRate = playbackSpeed

        // Time observer
        timeObserver = player?.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                self?.handleTimeUpdate(time)
            }
        }

        // Status observer
        statusObserver = item.observe(\.status) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.duration = item.duration.seconds.isFinite ? item.duration.seconds : 0
                    self.playbackError = nil
                    self.isReconnecting = false
                case .failed:
                    self.handlePlaybackError(item.error)
                default:
                    break
                }
            }
        }

        // Play/pause state for the UI: timeControlStatus, not raw rate — a seek
        // passes through .waitingToPlayAtSpecifiedRate where rate is 0 for a
        // moment, which made the pause icon flash to play. "Not paused" (playing
        // OR buffering-with-intent-to-play) is what the icon should reflect.
        rateObserver = player?.observe(\.timeControlStatus) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = player.timeControlStatus != .paused
                // Buffering: intends to play but isn't yet. Drives a spinner so a
                // momentarily-silent stream reads as loading, not stuck.
                self.isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                // Playback starts a moment after play(): without this the lock screen and the car
                // went on showing a paused talk at the position it started from.
                self.updateNowPlayingInfo()
            }
        }

        // End of track
        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleTrackEnded()
            }
        }

        // Mid-stream failure (network drop after the item was already playing).
        // item.status often STAYS .readyToPlay in this case, so without this
        // observer playback just silently stops and the retry path never runs.
        itemFailedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor in
                self?.handlePlaybackError(error)
            }
        }
    }

    private func handleTimeUpdate(_ time: CMTime) {
        currentPosition = time.seconds.isFinite ? time.seconds : 0
        if autoRetryCount > 0, player?.timeControlStatus == .playing,
           PlaybackMath.hasRecovered(failedAtMs: Int64(failedAt * 1000), positionMs: Int64(currentPosition * 1000)) {
            autoRetryCount = 0
        }
        countListening()

        // Auto-save every 5 seconds
        if isPlaying && Date().timeIntervalSince(lastSaveTime) > 5 {
            lastSaveTime = Date()
            savePlaybackState()
        }
    }

    /// Adds the time listened since the last tick and hands it to the anonymous play
    /// count every few seconds. Gaps (stalls, a paused player) are not listening.
    private func countListening() {
        guard isPlaying, let talk = currentTalk else { listenTick = nil; return }
        let now = Date()
        if let last = listenTick { listenedUnsent += min(max(now.timeIntervalSince(last), 0), 2) }
        listenTick = now
        guard listenedUnsent >= 5 else { return }
        let seconds = listenedUnsent
        listenedUnsent = 0
        Task { await UsageTracker.shared.listened(catNum: talk.catNum, seconds: seconds) }
    }

    private func handleTrackEnded() {
        guard let talk = currentTalk else { return }
        let nextIndex = currentTrackIndex + 1
        if nextIndex < talk.tracks.count {
            if sleepOption == .endOfTrack {
                // Sleep timer: load the next track but stay paused, so play continues from it.
                setSleepTimer(.off)
                playTrackByIndex(nextIndex)
                pause()
                return
            }
            playTrackByIndex(nextIndex)
        } else {
            // Read before the sleep timer forgets it: "End of this talk" means stop here.
            let sleeping = sleepOption == .endOfTalk
            if sleepOption == .endOfTrack || sleepOption == .endOfTalk { setSleepTimer(.off) }
            isPlaying = false
            Task { await UsageTracker.shared.finished(catNum: talk.catNum) }
            savePlaybackState() // records "completed" in recently listened
            // Clear the resume point so replaying starts from the beginning instead of
            // "resuming" the final 10 seconds, and the bar doesn't offer it after a restart.
            reachedEnd = true
            persistence.clearResumePoint(talk.catNum)
            updateNowPlayingInfo() // stop the lock screen advancing past the end
            // Played to the end: the account marks it finished on every device.
            Task { await HistoryRepository.shared.markFinished(talk.catNum) }
            if downloadManager.isDownloaded(talk.catNum) {
                deletePromptCatNum = talk.catNum
                showDeleteDownloadPrompt = true
            }
            upNext.talkEnded(talk, sleeping: sleeping)
        }
    }

    /// AVFoundation wraps the real URL error (e.g. AVFoundationErrorDomain -11800
    /// with the NSURLErrorDomain error nested in NSUnderlyingErrorKey) — walk the
    /// underlying-error chain to classify network failures correctly.
    private func isNetworkError(_ error: Error?) -> Bool {
        var current = error as NSError?
        var depth = 0
        while let ns = current, depth < 5 {
            if ns.domain == NSURLErrorDomain { return true }
            current = ns.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }

    private func handlePlaybackError(_ error: Error?) {
        let isNetwork = isNetworkError(error)
        print("Playback error: \(error?.localizedDescription ?? "unknown")")

        // Auto-retry: a few times for network errors, once for anything else.
        if let wait = PlaybackMath.retryDelayMs(isNetwork: isNetwork, retriesUsed: autoRetryCount) {
            autoRetryCount += 1
            failedAt = currentPosition
            // Visible feedback while retrying — otherwise the player looks dead
            // during the backoff waits.
            isReconnecting = true
            retryWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in self?.rebuildAndPlay() }
            }
            retryWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(wait) / 1000, execute: work)
        } else {
            isReconnecting = false
            playbackError = isNetwork
                ? "Couldn't load the audio. Please check your connection."
                : "Couldn't play this talk."
        }
    }

    /// Manual retry after an error — resets the auto-retry budget then reloads.
    func retry() {
        autoRetryCount = 0
        pausedByListener = false
        rebuildAndPlay()
    }

    /// Rebuild the player for the current track at the current position and play, unless the
    /// listener had paused.
    private func rebuildAndPlay() {
        guard let talk = currentTalk, let url = audioUrl(for: talk, trackIndex: currentTrackIndex) else { return }
        playbackError = nil
        let resumeAt = currentPosition
        setupPlayer(url: url)
        if resumeAt > 1 {
            player?.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600))
        }
        if pausedByListener {
            isReconnecting = false
        } else {
            player?.play()
            player?.rate = playbackSpeed
        }
        updateNowPlayingInfo()
    }

    func dismissDeletePrompt() {
        deletePromptCatNum = nil
        showDeleteDownloadPrompt = false
    }

    func confirmDeleteAfterPlayback() {
        guard let catNum = deletePromptCatNum ?? currentTalk?.catNum else { return }
        downloadManager.deleteDownload(catNum: catNum)
        deletePromptCatNum = nil
        showDeleteDownloadPrompt = false
    }

    // MARK: - Controls

    /// Explicit play — lock-screen/CarPlay "play" must never pause (a toggle
    /// desyncs whenever the system's notion of state diverges from ours).
    func play() {
        guard let player else {
            // No AVPlayer yet — e.g. playback state was restored at launch but
            // never started. Begin the restored talk at its saved position.
            if let talk = currentTalk { playTalk(talk) }
            return
        }
        // From a fresh start: the download it played from may just have been deleted.
        if reachedEnd, let talk = currentTalk { playTalk(talk, fromTrackIndex: 0); return }
        upNext.dismiss()
        pausedByListener = false
        activateSession()
        player.play()
        player.rate = playbackSpeed
        isPlaying = true
        playedThisSession = true
        updateNowPlayingInfo()
    }

    /// "Continue listening · 18 min left" while the restored talk hasn't been played yet.
    var continueListeningLabel: String? {
        guard let talk = currentTalk, !playedThisSession else { return nil }
        let total = PlaybackMath.totalDurationSeconds(talkDurationSeconds: talk.durationSeconds,
                                                      tracks: talk.tracks, playerDurationMs: Int64(duration * 1000))
        let left = PlaybackMath.timeLeftLabel(PlaybackMath.remainingSeconds(
            totalSeconds: total, tracks: talk.tracks, trackIndex: currentTrackIndex,
            positionInTrackMs: Int64(currentPosition * 1000)))
        return left.map { "Continue listening · \($0)" } ?? "Continue listening"
    }

    /// The Now Playing bar was swiped away: stop, drop the queue and forget the restore
    /// point so the bar stays hidden until something is played again. The talk's own
    /// resume position (and the account checkpoint) is kept.
    func dismissNowPlaying() {
        if isPlaying { pause() }
        cleanupPlayer()
        player?.replaceCurrentItem(with: nil)
        player = nil
        persistence.clearLastCatNum()
        currentTalk = nil
        isVisible = false
        isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Explicit pause — see play().
    func pause() {
        guard let player else { return }
        pausedByListener = true
        player.pause()
        isPlaying = false
        savePlaybackState()
        updateNowPlayingInfo()
    }

    func togglePlayPause() {
        if player?.rate ?? 0 > 0 {
            pause()
        } else {
            play()
        }
    }

    func seekTo(_ seconds: TimeInterval) {
        reachedEnd = false
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        currentPosition = seconds
        updateNowPlayingInfo()
    }

    /// Forward 30 s (v1.0 design; same on the lock screen).
    func seekForward() {
        let newPos = currentPosition + 30
        // With unknown duration (0), don't clamp — min(newPos, 0) would jump to the start.
        seekTo(duration > 0 ? min(newPos, duration) : newPos)
    }

    /// Back 15 s (v1.0 design; same on the lock screen).
    func seekBack() {
        let newPos = currentPosition - 15
        seekTo(max(newPos, 0))
    }

    func nextTrack() {
        guard let talk = currentTalk, currentTrackIndex + 1 < talk.tracks.count else { return }
        playTrackByIndex(currentTrackIndex + 1)
    }

    func previousTrack() {
        guard currentTrackIndex > 0 else { return }
        playTrackByIndex(currentTrackIndex - 1)
    }

    /// Pause after a while with a short fade out, or at the end of the track or talk.
    func setSleepTimer(_ option: SleepOption) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepEndsAt = nil
        player?.volume = 1
        sleepOption = option
        guard let minutes = option.minutes else { return }
        let ends = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepEndsAt = ends
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let end = self.sleepEndsAt else { return }
                let remaining = end.timeIntervalSinceNow
                self.player?.volume = SleepFade.volume(remaining: remaining)
                if remaining <= 0 {
                    self.pause()
                    self.setSleepTimer(.off)
                }
            }
        }
    }

    func setPlaybackSpeed(_ speed: Float) {
        playbackSpeed = speed
        persistence.playbackSpeed = speed
        if let player, player.rate > 0 {
            player.rate = speed
        }
        updateNowPlayingInfo()
    }

    // MARK: - State Persistence

    private func savePlaybackState() {
        guard let talk = currentTalk, !reachedEnd else { return } // finished: no place to keep
        let posMs = Int64(currentPosition * 1000)
        let durMs = Int64(duration * 1000)
        guard posMs > 0 || durMs > 0 else { return }

        persistence.savePlaybackState(
            catNum: talk.catNum, position: posMs,
            trackIndex: currentTrackIndex, duration: durMs
        )

        // Save the position on the FBA account too (what the website does while
        // playing): at most every 10 s while playing, always on pause/stop so the
        // account holds the final position.
        if AuthRepository.shared.isLoggedIn, !isPlaying || Date().timeIntervalSince(lastCheckpointTime) > 10 {
            lastCheckpointTime = Date()
            let trackId = talk.tracks[safe: currentTrackIndex]?.trackId ?? ""
            let seconds = Int(posMs / 1000)
            Task { await HistoryRepository.shared.postCheckpoint(catNum: talk.catNum, trackId: trackId, positionSeconds: seconds) }
        }

        // Update recently listened
        let tracks = talk.tracks
        let cumulativePos = PlaybackMath.cumulativePositionMs(
            tracks: tracks, trackIndex: currentTrackIndex, positionInTrackMs: posMs)
        let totalDur = PlaybackMath.totalDurationSeconds(
            talkDurationSeconds: talk.durationSeconds, tracks: tracks, playerDurationMs: durMs)

        persistence.updateRecentlyListened(PersistenceManager.RecentlyListened(
            catNum: talk.catNum, title: talk.title, speaker: talk.speaker,
            imageUrl: talk.imageUrl, positionMs: cumulativePos,
            trackIndex: currentTrackIndex, totalDurationSeconds: totalDur,
            timestamp: Date()
        ))
    }

    private func restoreLastPlayback() {
        guard let catNum = persistence.getLastCatNum(), persistence.hasResumePoint(catNum) else { return }
        let lastPos = persistence.getLastPosition(catNum)
        let lastTrackIndex = persistence.getLastTrackIndex(catNum)
        let lastDuration = persistence.getLastDuration(catNum)

        Task {
            guard let talk = await TalkRepository.shared.getTalkDetail(catNum) else { return }
            // The fetch can be slow (network). If the user started their own
            // playback meanwhile, applying the restore now would flip the UI to
            // the restored talk while the player keeps playing the other one —
            // and then auto-save would corrupt both talks' saved positions.
            guard player == nil, currentTalk == nil else { return }
            let trackDuration = talk.tracks[safe: lastTrackIndex]
                .map { TimeInterval($0.durationSeconds) }
                ?? (lastDuration > 0 ? TimeInterval(lastDuration) / 1000 : TimeInterval(talk.durationSeconds))

            currentTalk = talk
            isVisible = true
            currentPosition = min(TimeInterval(lastPos) / 1000, trackDuration)
            duration = trackDuration
            currentTrackIndex = lastTrackIndex
            isPlaying = false
            useRemaster = talk.hasRemaster && AppSettings.shared.useRemaster(talk.catNum)
            versionLocked = downloadManager.trackFileUrl(catNum: talk.catNum, trackIndex: 0) != nil
        }
    }

    // MARK: - Now Playing Info / Remote Commands

    /// Read aloud gives the lock screen back (it finished, was stopped, or a talk is playing).
    func takeRemoteControls() {
        let center = MPRemoteCommandCenter.shared()
        for command in Self.talkOnlyCommands(center) { command.isEnabled = true }
        if currentTalk == nil {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        } else {
            updateNowPlayingInfo()
        }
    }

    /// Skipping, chapters and the position slider mean nothing while a text is read aloud.
    static func talkOnlyCommands(_ center: MPRemoteCommandCenter) -> [MPRemoteCommand] {
        [center.skipForwardCommand, center.skipBackwardCommand, center.nextTrackCommand,
         center.previousTrackCommand, center.changePlaybackPositionCommand]
    }

    /// The rate is 0 while paused; the chosen speed goes along as the default rate.
    nonisolated static func rates(isPlaying: Bool, speed: Float) -> [String: Any] {
        [MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : Float(0),
         MPNowPlayingInfoPropertyDefaultPlaybackRate: speed]
    }

    private func updateNowPlayingInfo() {
        guard let talk = currentTalk, !ReadAloud.shared.hasRemoteControls else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: talk.tracks[safe: currentTrackIndex]?.title.nonEmpty ?? talk.title,
            MPMediaItemPropertyArtist: talk.speaker,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentPosition,
            MPMediaItemPropertyPlaybackDuration: duration,
        ]
        info.merge(Self.rates(isPlaying: isPlaying, speed: playbackSpeed)) { $1 }
        if talk.tracks.count > 1 {
            info[MPNowPlayingInfoPropertyChapterNumber] = currentTrackIndex
            info[MPNowPlayingInfoPropertyChapterCount] = talk.tracks.count
        }
        if let nowPlayingArtwork, nowPlayingArtworkUrl == talk.imageUrl {
            info[MPMediaItemPropertyArtwork] = nowPlayingArtwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        // Said outright: the car's play button otherwise showed "paused" after a talk had started.
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused

        // Fetch artwork lazily the first time we see a new talk's image, then refresh
        if nowPlayingArtworkUrl != talk.imageUrl, !talk.imageUrl.isEmpty {
            loadNowPlayingArtwork(urlString: talk.imageUrl)
        }
    }

    private func loadNowPlayingArtwork(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            await MainActor.run {
                guard let self else { return }
                self.nowPlayingArtwork = artwork
                self.nowPlayingArtworkUrl = urlString
                // Re-apply now that artwork is ready, but only if it's still the current talk
                if self.currentTalk?.imageUrl == urlString {
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if ReadAloud.shared.hasRemoteControls { ReadAloud.shared.resume() } else { self?.play() }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if ReadAloud.shared.hasRemoteControls { ReadAloud.shared.pause() } else { self?.pause() }
            }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if ReadAloud.shared.hasRemoteControls { ReadAloud.shared.toggle() } else { self?.togglePlayPause() }
            }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [30]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seekForward() }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seekBack() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seekTo(event.positionTime) }
            return .success
        }
    }

    // MARK: - Cleanup

    private func cleanupPlayer() {
        retryWorkItem?.cancel()
        retryWorkItem = nil
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let itemEndObserver { NotificationCenter.default.removeObserver(itemEndObserver) }
        if let itemFailedObserver { NotificationCenter.default.removeObserver(itemFailedObserver) }
        statusObserver?.invalidate()
        rateObserver?.invalidate()
        timeObserver = nil
        itemEndObserver = nil
        itemFailedObserver = nil
        statusObserver = nil
        rateObserver = nil
    }
}

// MARK: - Helpers

private extension CMTime {
    init(milliseconds: Int64) {
        self = CMTime(seconds: Double(milliseconds) / 1000, preferredTimescale: 600)
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
