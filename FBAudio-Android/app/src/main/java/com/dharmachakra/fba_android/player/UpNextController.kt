package com.dharmachakra.fba_android.player

import android.content.Context
import androidx.media3.common.Player
import com.dharmachakra.fba_android.data.local.AppSettings
import com.dharmachakra.fba_android.data.repository.ContentRepository
import com.dharmachakra.fba_android.data.repository.TalkRepository
import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.SearchResult
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject
import javax.inject.Singleton

/**
 * What happens when a talk finishes: works out the next talk ([UpNextRules.pick]), offers it
 * through [state] (the Up next sheet) and, with "Play the next talk automatically" on, starts it
 * after a 10 second countdown. Lives with the playback service's player so the next talk also
 * starts with the screen locked, from the notification or in the car.
 */
@Singleton
class UpNextController @Inject constructor(
    @ApplicationContext context: Context,
    private val talks: TalkRepository,
    private val content: ContentRepository,
    private val resolver: PlaybackResolver,
    private val settings: AppSettings,
    private val sleepTimer: SleepTimer,
) {
    data class State(
        val endedCatNum: String,
        val next: SearchResult,
        val more: List<SearchResult>,
        /** Seconds until [next] starts by itself; null when it will not. */
        val secondsLeft: Int?,
        val showSupport: Boolean,
        /** The talk that finished was a remastered one: the sheet keeps its gold. */
        val remastered: Boolean,
    )

    private val prefs = context.getSharedPreferences("up_next", Context.MODE_PRIVATE)
    private val _state = MutableStateFlow<State?>(null)
    val state: StateFlow<State?> = _state

    private var player: Player? = null
    private var scope: CoroutineScope? = null
    private var job: Job? = null

    /** Attach to the service's player. [scope] must be a main-thread scope. Attach before the sleep timer. */
    fun attach(player: Player, scope: CoroutineScope) {
        this.player = player
        this.scope = scope
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_ENDED) {
                    player.currentMediaItem?.queuedChapter()?.let { onTalkEnded(it.catNum) }
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                // Anything playing again (the next talk, or a replay) closes the offer.
                if (isPlaying) dismiss()
            }
        })
    }

    private fun onTalkEnded(catNum: String) {
        val scope = scope ?: return
        // Up next is about talks; a podcast episode has no series or related talks to offer.
        if (com.dharmachakra.fba_android.domain.PodcastRules.isEpisode(catNum)) return
        // "End of this talk" on the sleep timer means stop here.
        val sleeping = sleepTimer.state.value.option == SleepOption.END_OF_TALK
        job?.cancel()
        job = scope.launch {
            val talk = runCatching { talks.getTalkDetail(catNum) }.getOrNull()
            val series = talk?.seriesHref?.takeIf { it.isNotBlank() }?.let { href ->
                runCatching { content.getPage(ContentSource.Series(href), 1).items }.getOrNull()
            } ?: emptyList()
            val related = runCatching { talks.getRelatedTalks(catNum) }.getOrDefault(emptyList())
            val pick = UpNextRules.pick(catNum, series, related) ?: return@launch

            val finished = prefs.getInt(KEY_FINISHED, 0) + 1
            prefs.edit().putInt(KEY_FINISHED, finished).apply()
            var left: Int? = if (settings.autoplayNext.value && !sleeping) UpNextRules.COUNTDOWN_SECONDS else null
            _state.value = State(
                endedCatNum = catNum,
                next = pick.next,
                more = pick.more,
                secondsLeft = left,
                showSupport = UpNextRules.showSupport(finished, prefs.getLong(KEY_SUPPORT_TAPPED, 0), System.currentTimeMillis()),
                remastered = talk?.hasRemaster == true,
            )
            while (left != null && left > 0) {
                delay(1_000)
                left -= 1
                _state.value = _state.value?.copy(secondsLeft = left)
            }
            if (left != null) start(pick.next.catNum)
        }
    }

    /** "Play now", or the end of the countdown. */
    fun playNow() {
        val next = _state.value?.next ?: return
        job?.cancel()
        job = scope?.launch { start(next.catNum) }
    }

    /** "Not now", a swipe down, or something else started playing. */
    fun dismiss() {
        job?.cancel()
        job = null
        _state.value = null
    }

    /** The listener tapped Support: leave them be for a few days. */
    fun supportTapped() {
        prefs.edit().putLong(KEY_SUPPORT_TAPPED, System.currentTimeMillis()).apply()
    }

    private suspend fun start(catNum: String) {
        val player = player ?: return
        val prepared = runCatching { resolver.prepare(catNum) }.getOrNull()
        if (prepared == null) {
            _state.value = null
            return
        }
        val (index, position) = resolver.resumePoint(prepared.talk, prepared.items.size)
        player.setMediaItems(prepared.items, index, position)
        player.prepare()
        player.play()
        _state.value = null
    }

    private companion object {
        const val KEY_FINISHED = "finished_count"
        const val KEY_SUPPORT_TAPPED = "support_tapped_at"
    }
}
