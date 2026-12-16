package com.dharmachakra.fba_android.data.repository

import com.dharmachakra.fba_android.domain.PodcastRules
import com.dharmachakra.fba_android.api.apis.MeApi
import com.dharmachakra.fba_android.api.models.CheckpointUpdate
import com.dharmachakra.fba_android.api.models.HistoryAction
import com.dharmachakra.fba_android.api.models.ContinueItem
import com.dharmachakra.fba_android.api.models.HistoryItem
import com.dharmachakra.fba_android.api.models.HistoryView
import com.dharmachakra.fba_android.api.models.ListenRequest
import com.dharmachakra.fba_android.data.auth.AuthRepository
import com.dharmachakra.fba_android.data.local.RecentlyListenedDao
import com.dharmachakra.fba_android.data.local.RecentlyListenedEntity
import com.dharmachakra.fba_android.ui.player.PlaybackMath
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.time.OffsetDateTime

/**
 * Two-way sync of listening history with the FBA account (`/api/v2/me`): the
 * per-user history (talk + time) and a per-talk resume position ("checkpoint").
 * Everything here is best-effort and silent — the local store stays the source
 * of truth offline.
 */
class HistoryRepository(
    private val me: MeApi,
    private val auth: AuthRepository,
    private val recentlyListenedDao: RecentlyListenedDao,
    private val talkRepository: TalkRepository,
) {
    companion object {
        /**
         * The account's history row merged with what this phone already knows:
         * a new talk is added, and the newer listen time wins. Pure.
         */
        /**
         * A talk in progress on the account (`/me/continue-listening`) merged with what this
         * phone knows. The account's position wins, as everywhere when signed in; it is worked
         * out from the talk's length and the time the account says is left. With either
         * unknown, the phone's own position is kept (the caller then looks the talk up). Pure.
         */
        fun mergeContinue(existing: RecentlyListenedEntity?, item: ContinueItem): RecentlyListenedEntity {
            val updatedAt = item.checkpoint.updatedAt.toInstant().toEpochMilli()
            val base = existing ?: RecentlyListenedEntity(
                catNum = item.talk.id,
                title = item.talk.title,
                speaker = item.talk.subtitle ?: item.talk.speaker ?: "",
                imageUrl = item.talk.image ?: "",
                listenedAt = updatedAt,
            )
            val total = (item.talk.durationSeconds ?: 0).takeIf { it > 0 } ?: base.totalDurationSeconds
            val remaining = item.remainingSeconds
            val known = (item.talk.durationSeconds ?: 0) > 0 && remaining != null
            return base.copy(
                listenedAt = maxOf(base.listenedAt, updatedAt),
                totalDurationSeconds = total,
                positionMs = if (known) (total - remaining!!).coerceIn(0, total) * 1000L else base.positionMs,
            )
        }

        /** Whether [mergeContinue] could place the talk without looking it up. */
        fun hasPosition(item: ContinueItem): Boolean = (item.talk.durationSeconds ?: 0) > 0 && item.remainingSeconds != null

        fun merge(existing: RecentlyListenedEntity?, item: HistoryItem): RecentlyListenedEntity {
            val listenedAt = item.lastListenedAt.toInstant().toEpochMilli()
            val base = existing ?: RecentlyListenedEntity(
                catNum = item.talk.id,
                title = item.talk.title,
                speaker = item.talk.subtitle ?: item.talk.speaker ?: "",
                imageUrl = item.talk.image ?: "",
                listenedAt = listenedAt,
            )
            val total = base.totalDurationSeconds.takeIf { it > 0 } ?: (item.talk.durationSeconds ?: 0)
            // Finished on the account (played to the end, or marked finished on another device)
            // and not played on this phone since: it leaves Continue listening here too.
            val finishedAt = item.checkpoint?.finishedAt?.toInstant()?.toEpochMilli()
            val finished = finishedAt != null && total > 0 && (existing == null || existing.listenedAt <= finishedAt)
            return base.copy(
                listenedAt = maxOf(base.listenedAt, listenedAt),
                totalDurationSeconds = total,
                positionMs = if (finished) total * 1000L else base.positionMs,
            )
        }
    }

    /**
     * Merge the account's history into Recently listened: talks not yet known
     * locally are added, timestamps take the newer of the two, and positions
     * come from the account's checkpoints (which always win when signed in).
     */
    suspend fun syncFromServer(maxItems: Int = 30) {
        if (!auth.isLoggedIn) return
        val items = withContext(Dispatchers.IO) {
            try { me.listHistory(HistoryView.RECENT, page = 1, pageSize = maxItems).items } catch (_: Exception) { null }
        } ?: return
        val local = recentlyListenedDao.getAllOnce().associateBy { it.catNum }
        val synced = items.distinctBy { it.talk.id }.map { it to merge(local[it.talk.id], it) }
        // A position is a chapter + seconds; turning it into a place in the whole talk
        // needs the chapter lengths, so talks with a saved position are fetched (a few at a time).
        val withPositions = coroutineScope {
            val gate = Semaphore(4)
            synced.map { (item, entity) ->
                async { if (item.checkpoint == null || item.checkpoint.finishedAt != null) entity else gate.withPermit { applyCheckpoint(entity) } }
            }.awaitAll()
        }
        for (entity in withPositions) recentlyListenedDao.upsert(entity)
        syncContinueListening()
        recentlyListenedDao.pruneOld()
    }

    /**
     * The account's own list of talks in progress, which also covers talks started on another
     * device longer ago than the recent history reaches. Each one joins Recently listened with
     * the account's position, so Continue listening shows the same talks everywhere.
     */
    private suspend fun syncContinueListening() {
        val items = withContext(Dispatchers.IO) {
            try { me.getContinueListening(page = 1, pageSize = 24).items } catch (_: Exception) { null }
        } ?: return
        val local = recentlyListenedDao.getAllOnce().associateBy { it.catNum }
        for (item in items.distinctBy { it.talk.id }) {
            val merged = mergeContinue(local[item.talk.id], item)
            recentlyListenedDao.upsert(if (hasPosition(item)) merged else applyCheckpoint(merged))
        }
    }

    /** Fill position/duration from the account's checkpoint on the talk; unchanged if unavailable. */
    private suspend fun applyCheckpoint(entity: RecentlyListenedEntity): RecentlyListenedEntity {
        val talk = try { talkRepository.fetchTalkDetail(entity.catNum, forceRefresh = true) } catch (_: Exception) { null }
            ?: return entity
        val totalSeconds = PlaybackMath.totalDurationSeconds(talk.durationSeconds, talk.tracks, 0)
        val cp = talk.checkpoint ?: return if (entity.totalDurationSeconds == 0) entity.copy(totalDurationSeconds = totalSeconds) else entity
        val trackIndex = talk.tracks.indexOfFirst { it.trackId == cp.trackId }.coerceAtLeast(0)
        val positionMs = PlaybackMath.cumulativePositionMs(talk.tracks, trackIndex, cp.timeSeconds * 1000L)
        return entity.copy(
            title = entity.title.ifBlank { talk.title },
            speaker = entity.speaker.ifBlank { talk.speaker },
            imageUrl = entity.imageUrl.ifBlank { talk.imageUrl },
            positionMs = positionMs,
            trackIndex = trackIndex,
            totalDurationSeconds = totalSeconds,
        )
    }

    /** Record a play on the account, so the website's history shows app listens. */
    suspend fun recordStreamStart(catNum: String) {
        if (!auth.isLoggedIn || PodcastRules.isEpisode(catNum)) return
        quietly { me.recordListen(ListenRequest(catNum, HistoryAction.STREAM_START, OffsetDateTime.now())) }
    }

    /** Save the resume position on the account. [finished] marks the talk as played to the end. */
    suspend fun postCheckpoint(catNum: String, trackId: String, positionSeconds: Int, finished: Boolean = false) {
        if (!auth.isLoggedIn || trackId.isBlank() || PodcastRules.isEpisode(catNum)) return
        quietly { me.saveCheckpoint(catNum, CheckpointUpdate(trackId, positionSeconds, OffsetDateTime.now(), finished)) }
    }

    /**
     * Tell the account a talk is finished (the Continue listening swipe, or playing to the
     * end), so it leaves Continue listening on every device. The position sent is the end
     * of the last chapter, because a checkpoint needs a real chapter id.
     */
    suspend fun markFinished(catNum: String) {
        if (!auth.isLoggedIn || PodcastRules.isEpisode(catNum)) return
        val last = talkRepository.getTalkDetail(catNum)?.tracks?.lastOrNull { it.trackId.isNotBlank() } ?: return
        postCheckpoint(catNum, last.trackId, last.durationSeconds.coerceAtLeast(0), finished = true)
    }

    /** Remove everything the account remembers about listening: the history and every saved position. */
    suspend fun clearAccountHistory() {
        if (!auth.isLoggedIn) return
        quietly { me.clearHistory() }
        quietly { me.clearCheckpoints() }
    }

    private suspend fun quietly(block: () -> Unit) = withContext(Dispatchers.IO) {
        try { block() } catch (_: Exception) { /* offline or session gone — silent */ }
    }
}
