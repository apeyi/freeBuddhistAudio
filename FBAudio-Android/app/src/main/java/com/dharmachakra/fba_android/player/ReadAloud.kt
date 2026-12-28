package com.dharmachakra.fba_android.player

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.dharmachakra.fba_android.domain.TranscriptText
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.util.Locale
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Read aloud: reads a transcript with the phone's own voice (Android text-to-speech, on-device
 * voices only, so it costs nothing and works offline). One text at a time, sentence by sentence,
 * so the reader can show the sentence being read and pausing resumes at that sentence.
 *
 * Taking audio focus pauses a playing talk, and a talk starting to play pauses the reading.
 */
@Singleton
class ReadAloud @Inject constructor(@ApplicationContext private val context: Context) {

    data class State(
        /** The text being read (its reader id), so a reader knows the reading is its own. */
        val key: String,
        val title: String,
        val imageUrl: String,
        /** The reader's route, so the bar can go back to the text. */
        val route: String,
        val paragraph: Int,
        val span: TranscriptText.Span,
        val speaking: Boolean,
    )

    private val _state = MutableStateFlow<State?>(null)
    val state: StateFlow<State?> = _state

    private val main = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()
    private val focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(attributes)
        .setOnAudioFocusChangeListener({ change -> if (change < 0) main.post { pause() } }, main)
        .build()

    private var tts: TextToSpeech? = null
    private var ready = false
    private var texts: List<String> = emptyList()
    private var queue: List<TranscriptText.Utterance> = emptyList()
    private var index = 0
    private var language = ""
    /** Bumped on every start/pause/stop so callbacks from an earlier utterance are ignored. */
    private var session = 0

    /**
     * The headphone and car buttons work the reading: from when it starts until it ends or a
     * talk plays. Android offers them to the talk player first, because the voice's sound comes
     * from the phone's speech app and not from this one (see `PlaybackService`).
     */
    var hasButtons = false
        private set

    /** A talk is playing: the buttons are its own again. */
    fun releaseButtons() { hasButtons = false }

    /** Acts on a media button when the reading has them. True when it did. */
    fun onMediaKey(keyCode: Int): Boolean {
        val s = _state.value ?: return false
        if (!hasButtons) return false
        when (ReadAloudKeys.action(keyCode, s.speaking)) {
            ReadAloudKeys.Action.PAUSE -> pause()
            ReadAloudKeys.Action.RESUME -> resume()
            ReadAloudKeys.Action.STOP -> stop()
            ReadAloudKeys.Action.NOTHING -> Unit
        }
        return true
    }

    /** Start reading [paragraphs] from paragraph [from]. */
    fun start(
        key: String, title: String, imageUrl: String, route: String,
        paragraphs: List<TranscriptText.Paragraph>, from: Int = 0, languageCode: String = "",
    ) {
        val q = TranscriptText.speechQueue(paragraphs, from).ifEmpty { TranscriptText.speechQueue(paragraphs) }
        if (q.isEmpty()) return
        session++
        tts?.stop()
        texts = paragraphs.map { it.text }
        queue = q
        index = 0
        language = languageCode
        _state.value = State(key, title, imageUrl, route, q[0].paragraph, q[0].span, speaking = true)
        hasButtons = true
        ReadAloudService.start(context)   // lock-screen controls
        speakCurrent()
    }

    fun toggle() { if (_state.value?.speaking == true) pause() else resume() }

    /** Stop the voice but keep the place. */
    fun pause() {
        val s = _state.value ?: return
        if (!s.speaking) return
        session++
        tts?.stop()
        audio.abandonAudioFocusRequest(focusRequest)
        _state.value = s.copy(speaking = false)
    }

    /** Carry on from the sentence it stopped in. */
    fun resume() {
        val s = _state.value ?: return
        if (s.speaking) return
        session++
        _state.value = s.copy(speaking = true)
        hasButtons = true
        ReadAloudService.start(context)
        speakCurrent()
    }

    fun stop() {
        session++
        tts?.stop()
        audio.abandonAudioFocusRequest(focusRequest)
        _state.value = null
        hasButtons = false
        queue = emptyList()
        texts = emptyList()
    }

    private fun speakCurrent() {
        val engine = tts
        if (engine == null) {
            // Created on first use; speaking starts once the engine reports it is ready.
            tts = TextToSpeech(context) { status ->
                main.post {
                    if (status == TextToSpeech.SUCCESS) {
                        ready = true
                        tts?.setOnUtteranceProgressListener(listener)
                        tts?.setAudioAttributes(attributes)
                        if (_state.value?.speaking == true) speakCurrent()
                    } else {
                        tts = null
                        stop()
                    }
                }
            }
            return
        }
        if (!ready) return
        val u = queue.getOrNull(index) ?: run { stop(); return }
        val text = texts.getOrNull(u.paragraph)?.substring(u.span.start, u.span.end)?.trim().orEmpty()
        if (text.isEmpty()) { advance(session); return }
        if (audio.requestAudioFocus(focusRequest) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            _state.value = _state.value?.copy(speaking = false)
            return
        }
        chooseVoice(engine)
        _state.value = _state.value?.copy(paragraph = u.paragraph, span = u.span)
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, Bundle(), "$session:$index")
    }

    /** The text's language when the phone has a voice for it, and never a voice that needs the network. */
    private fun chooseVoice(engine: TextToSpeech) {
        try {
            val locale = if (language.isNotBlank()) Locale.forLanguageTag(language) else Locale.getDefault().takeIf { it.language == "en" } ?: Locale.UK
            if (engine.isLanguageAvailable(locale) >= TextToSpeech.LANG_AVAILABLE) engine.language = locale
            val current = engine.voice
            if (current != null && current.isNetworkConnectionRequired) {
                engine.voices?.filter { it.locale.language == current.locale.language && !it.isNetworkConnectionRequired }
                    ?.maxByOrNull { it.quality }?.let { engine.voice = it }
            }
        } catch (_: Exception) {
            // Some engines throw on voice queries: the default voice still reads.
        }
    }

    private fun advance(forSession: Int) {
        if (forSession != session) return
        index++
        if (index >= queue.size) stop() else speakCurrent()
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {}
        override fun onDone(utteranceId: String?) { finished(utteranceId) }
        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String?) { finished(utteranceId) }
        override fun onError(utteranceId: String?, errorCode: Int) { finished(utteranceId) }

        private fun finished(utteranceId: String?) {
            val forSession = utteranceId?.substringBefore(':')?.toIntOrNull() ?: return
            main.post { advance(forSession) }
        }
    }
}
