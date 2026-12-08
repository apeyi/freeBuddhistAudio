package com.dharmachakra.fba_android.data.usage

import kotlinx.serialization.Serializable
import java.time.OffsetDateTime
import java.time.temporal.ChronoUnit

/** One anonymous count waiting to be sent to `POST /usage`. [at] is local time with its UTC offset. */
@Serializable
data class QueuedUsage(val id: String, val kind: String, val at: String, val catNum: String? = null)

/**
 * The rules for FBA's anonymous usage counts (installs, phones in use each month, plays).
 * Nothing here identifies a phone or a person. Pure; unit-tested in `UsageRulesTest`.
 */
object UsageRules {
    const val INSTALL = "install"
    const val ACTIVE_MONTH = "activeMonth"
    const val PLAY = "play"

    /** A talk counts as played once it has been listened to for this long. */
    const val PLAY_THRESHOLD_MS = 30_000L
    /** The server takes at most this many events per request. */
    const val BATCH_SIZE = 100
    /** The server ignores events older than this, so they are not worth keeping. */
    const val MAX_AGE_DAYS = 60L
    /** Upper bound on what a phone that never gets online keeps. */
    const val MAX_QUEUE = 500
    /** How many talks to remember as already counted. */
    const val MAX_COUNTED = 300

    /** The phone's own calendar month, e.g. "2026-12". */
    fun monthKey(now: OffsetDateTime): String = "%04d-%02d".format(now.year, now.monthValue)

    /** `at` as the server wants it: local time with the UTC offset, to the second. */
    fun timestamp(now: OffsetDateTime): String = now.truncatedTo(ChronoUnit.SECONDS).toString()

    /**
     * What to send when the app is opened: `install` once ever (with `activeMonth`),
     * then `activeMonth` on the first launch of each calendar month.
     */
    fun launchKinds(installSent: Boolean, lastMonthSent: String?, thisMonth: String): List<String> = buildList {
        if (!installSent) add(INSTALL)
        if (!installSent || lastMonthSent != thisMonth) add(ACTIVE_MONTH)
    }

    /** Drops events too old for the server to count, and the oldest ones beyond [MAX_QUEUE]. */
    fun prune(queue: List<QueuedUsage>, now: OffsetDateTime): List<QueuedUsage> {
        val cutoff = now.minusDays(MAX_AGE_DAYS)
        return queue.filter { e ->
            val at = runCatching { OffsetDateTime.parse(e.at) }.getOrNull()
            at != null && !at.isBefore(cutoff)
        }.takeLast(MAX_QUEUE)
    }

    /**
     * Whether a sent batch leaves the queue. Any 2xx was received (unusable events are
     * skipped server-side); a 400 means the batch itself is malformed and will never be
     * accepted. Everything else (429, 5xx, not live yet) is tried again later.
     */
    fun dropAfter(httpStatus: Int): Boolean = httpStatus in 200..299 || httpStatus == 400

    /** Remembers [catNum] as counted, forgetting the oldest beyond [MAX_COUNTED]. */
    fun rememberCounted(counted: List<String>, catNum: String): List<String> =
        (counted - catNum + catNum).takeLast(MAX_COUNTED)
}

/**
 * Decides when a talk counts as a play: after [UsageRules.PLAY_THRESHOLD_MS] of actual
 * listening. Pausing and resuming carry on the same count; switching talk starts again.
 * Whether the talk was already counted is the caller's memory (it outlives the app).
 */
class PlayCounter(private val thresholdMs: Long = UsageRules.PLAY_THRESHOLD_MS) {
    private var catNum: String? = null
    private var listenedMs = 0L

    /** Adds listening time. True exactly when this talk should now be counted. */
    fun listened(catNum: String, elapsedMs: Long, alreadyCounted: Boolean): Boolean {
        if (catNum != this.catNum) { this.catNum = catNum; listenedMs = 0 }
        if (elapsedMs <= 0) return false
        val before = listenedMs
        listenedMs += elapsedMs
        return !alreadyCounted && before < thresholdMs && listenedMs >= thresholdMs
    }

    /** The talk ended; listening to it again is a new play. */
    fun finished(catNum: String) { if (catNum == this.catNum) listenedMs = 0 }
}
