package com.dharmachakra.fba_android.player

import com.dharmachakra.fba_android.domain.model.SearchResult

/** Pure rules for the Up next sheet shown when a talk finishes (SPEC "Up next (talk finished)"). */
object UpNextRules {
    /** With "Play the next talk automatically" on, the next talk starts this long after one ends. */
    const val COUNTDOWN_SECONDS = 10
    /** The support box shows on every third finished talk, so it stays warm rather than nagging. */
    const val SUPPORT_EVERY = 3
    /** ... and never within three days of the listener tapping Support there. */
    const val SUPPORT_QUIET_MS = 3L * 24 * 60 * 60 * 1000

    data class Pick(val next: SearchResult, val more: List<SearchResult>)

    /**
     * What plays next after [current]: the following talk of its series when it is in one,
     * otherwise the first related talk. [Pick.more] is up to two further related talks.
     * Null when there is nothing to offer.
     */
    fun pick(current: String, series: List<SearchResult>, related: List<SearchResult>): Pick? {
        val talks = related.filter { it.isTalk && it.catNum != current }.distinctBy { it.catNum }
        val at = series.indexOfFirst { it.catNum == current }
        val nextInSeries = if (at >= 0) series.drop(at + 1).firstOrNull { it.isTalk } else null
        val next = nextInSeries ?: talks.firstOrNull() ?: return null
        return Pick(next, talks.filter { it.catNum != next.catNum }.take(2))
    }

    /** "Starting in 10 seconds"; null when the next talk will not start by itself. */
    fun countdownLabel(secondsLeft: Int?): String? = when {
        secondsLeft == null || secondsLeft < 0 -> null
        secondsLeft == 1 -> "Starting in 1 second"
        else -> "Starting in $secondsLeft seconds"
    }

    /** Whether to show "Did this talk help you?" after the [finishedCount]th finished talk. */
    fun showSupport(finishedCount: Int, lastSupportTapMs: Long, nowMs: Long): Boolean =
        finishedCount > 0 && finishedCount % SUPPORT_EVERY == 0 &&
            (lastSupportTapMs <= 0 || nowMs - lastSupportTapMs >= SUPPORT_QUIET_MS)
}
