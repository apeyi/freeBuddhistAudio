import Foundation
import AVFoundation
import MediaPlayer

/// Read aloud: reads a transcript with the iPhone's own voice (`AVSpeechSynthesizer`, whose
/// voices are all on the device, so it costs nothing and works offline). One text at a time,
/// sentence by sentence, so the reader can show the sentence being read and pausing resumes at
/// that sentence.
///
/// Starting to read pauses a playing talk, and a talk starting to play pauses the reading
/// (see `AudioPlayer.activateSession`). Mirrors Android `ReadAloud`.
@MainActor
final class ReadAloud: ObservableObject {
    static let shared = ReadAloud()

    /// How the reader for a text was opened, so the Read aloud bar can go back to it.
    struct Reader: Hashable {
        var transcriptUrl = ""
        var catNum = ""
        var textId = ""
        var query = ""
    }

    struct State: Equatable {
        /// The text being read (its reader id), so a reader knows the reading is its own.
        let key: String
        let title: String
        let imageUrl: String
        /// The reader to go back to from the bar.
        let reader: Reader
        var paragraph: Int
        var span: TranscriptText.Span
        var speaking: Bool
    }

    /// The text being read or paused; nil when nothing is.
    @Published private(set) var state: State?

    /// The reader on screen just now (set by the reader itself), so the bar does not open a
    /// second copy of the page the listener is already on.
    var readerOnScreen: Reader?

    private let synthesizer = AVSpeechSynthesizer()
    private let events = SpeechEvents()
    private var texts: [String] = []
    private var queue: [TranscriptText.Utterance] = []
    private var index = 0
    private var voice: AVSpeechSynthesisVoice?
    /// The sentence the voice is on. Reports about any other utterance (one that was stopped) are ignored.
    private var currentUtterance: AVSpeechUtterance?
    /// A phone call or alarm cut the reading off (see `interruptionBegan`).
    private var interrupted = false
    /// When the system last cut the voice off mid-sentence: its report can arrive just before
    /// the audio session says an interruption began.
    private var cutOffAt: Date?

    /// The lock screen shows the text and its buttons work the reading: from when it starts
    /// until it ends or a talk plays.
    private(set) var hasRemoteControls = false
    private var artwork: (url: String, image: MPMediaItemArtwork)?

    private init() {
        synthesizer.delegate = events
    }

    /// Start reading `paragraphs` from paragraph `from`.
    func start(key: String, title: String, imageUrl: String, reader: Reader,
               paragraphs: [TranscriptText.Paragraph], from: Int = 0, languageCode: String = "") {
        var q = TranscriptText.speechQueue(paragraphs, from: from)
        if q.isEmpty { q = TranscriptText.speechQueue(paragraphs) }
        guard let first = q.first else { return }
        halt()
        interrupted = false
        texts = paragraphs.map { $0.text }
        queue = q
        index = 0
        voice = Self.chooseVoice(languageCode)
        state = State(key: key, title: title, imageUrl: imageUrl, reader: reader,
                      paragraph: first.paragraph, span: first.span, speaking: true)
        if hasRemoteControls { // another text was being read
            showOnLockScreen()
            loadArtwork()
        }
        speakCurrent()
    }

    func toggle() {
        if state?.speaking == true { pause() } else { resume() }
    }

    /// Stop the voice but keep the place.
    func pause() {
        interrupted = false
        guard var s = state, s.speaking else { return }
        halt()
        s.speaking = false
        state = s
        showOnLockScreen()
    }

    /// Carry on from the sentence it stopped in.
    func resume() {
        interrupted = false
        guard var s = state, !s.speaking else { return }
        s.speaking = true
        state = s
        showOnLockScreen()
        speakCurrent()
    }

    func stop() {
        halt()
        interrupted = false
        state = nil
        queue = []
        texts = []
        artwork = nil
        guard hasRemoteControls else { return }
        releaseRemoteControls()
        AudioPlayer.shared.takeRemoteControls()
    }

    // MARK: - Lock screen (the buttons are set up by AudioPlayer, which passes them on)

    /// A talk starts to play: it shows itself on the lock screen from here on.
    func releaseRemoteControls() {
        guard hasRemoteControls else { return }
        hasRemoteControls = false
        for command in AudioPlayer.talkOnlyCommands(.shared()) { command.isEnabled = true }
    }

    private func takeRemoteControls() {
        guard !hasRemoteControls else { return }
        hasRemoteControls = true
        for command in AudioPlayer.talkOnlyCommands(.shared()) { command.isEnabled = false }
        showOnLockScreen()
        loadArtwork()
    }

    private func showOnLockScreen() {
        guard hasRemoteControls, let s = state else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = Self.nowPlayingInfo(
            s, artwork: artwork?.url == s.imageUrl ? artwork?.image : nil)
        MPNowPlayingInfoCenter.default().playbackState = s.speaking ? .playing : .paused
    }

    /// What the lock screen shows for a text. A reading has no length, so there is no time line.
    nonisolated static func nowPlayingInfo(_ s: State, artwork: MPMediaItemArtwork?) -> [String: Any] {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: s.title,
            MPMediaItemPropertyArtist: "Read aloud",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: s.speaking ? 1.0 : 0.0,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        return info
    }

    private func loadArtwork() {
        guard let address = state?.imageUrl, artwork?.url != address, let url = URL(string: address) else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data),
                  state?.imageUrl == address else { return }
            artwork = (address, MPMediaItemArtwork(boundsSize: image.size) { _ in image })
            showOnLockScreen()
        }
    }

    // MARK: - Interruptions (called by AudioPlayer, which listens to the audio session)

    /// A phone call, Siri or an alarm took the audio.
    func interruptionBegan() {
        if state?.speaking == true {
            pause()
            interrupted = true
        } else if let cutOffAt, state != nil, Date().timeIntervalSince(cutOffAt) < 2 {
            interrupted = true
        }
    }

    /// The interruption is over. True when it was the reading that was cut off (it carries on
    /// when the system says to), so the caller leaves the talk as it was.
    func interruptionEnded(shouldResume: Bool) -> Bool {
        guard interrupted else { return false }
        interrupted = false
        if shouldResume { resume() }
        return true
    }

    // MARK: - Speaking

    /// Silence the voice and forget the utterance in flight, so its reports are ignored.
    private func halt() {
        currentUtterance = nil
        if synthesizer.isSpeaking || synthesizer.isPaused {
            _ = synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func speakCurrent() {
        // Skip anything with nothing to say.
        var text = ""
        while index < queue.count {
            text = spokenText(queue[index])
            if !text.isEmpty { break }
            index += 1
        }
        guard index < queue.count else {
            stop()
            return
        }
        let u = queue[index]
        // One voice at a time: a talk that is playing pauses.
        if AudioPlayer.shared.isPlaying { AudioPlayer.shared.pause() }
        try? AVAudioSession.sharedInstance().setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        currentUtterance = utterance
        if var s = state {
            s.paragraph = u.paragraph
            s.span = u.span
            state = s
        }
        takeRemoteControls()
        synthesizer.speak(utterance)
    }

    private func spokenText(_ u: TranscriptText.Utterance) -> String {
        guard u.paragraph >= 0 && u.paragraph < texts.count else { return "" }
        return TranscriptText.Paragraph(text: texts[u.paragraph]).substring(u.span)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The voice finished `utterance` (`finished`) or was cut off before its end.
    fileprivate func utteranceEnded(_ utterance: AVSpeechUtterance, finished: Bool) {
        guard utterance === currentUtterance else { return }
        currentUtterance = nil
        guard state?.speaking == true else { return }
        if finished {
            index += 1
            if index >= queue.count { stop() } else { speakCurrent() }
        } else {
            // Cut off by the system: keep the place, as if paused.
            pause()
            cutOffAt = Date()
        }
    }

    /// The text's language when the iPhone has a voice for it, otherwise English. The listener's
    /// own choice of voice (Settings, Accessibility, Spoken Content) is used when it is in that language.
    private static func chooseVoice(_ languageCode: String) -> AVSpeechSynthesisVoice? {
        let device = AVSpeechSynthesisVoice.currentLanguageCode()
        let code = languageCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !code.isEmpty && code != "en" {
            if matches(device, code), let own = AVSpeechSynthesisVoice(language: device) { return own }
            if let best = bestVoice(code) { return best }
        }
        let english = matches(device, "en") ? device : "en-GB"
        return AVSpeechSynthesisVoice(language: english) ?? bestVoice("en")
    }

    /// Whether the BCP 47 tag `tag` ("de-DE") is in language `code` ("de").
    private static func matches(_ tag: String, _ code: String) -> Bool {
        let t = tag.lowercased()
        return t == code || t.hasPrefix(code + "-")
    }

    private static func bestVoice(_ code: String) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { matches($0.language, code) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
    }
}

/// `AVSpeechSynthesizer` reports from its own queue; this hands each report to the main actor.
private final class SpeechEvents: NSObject, AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in ReadAloud.shared.utteranceEnded(utterance, finished: true) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in ReadAloud.shared.utteranceEnded(utterance, finished: false) }
    }
}
