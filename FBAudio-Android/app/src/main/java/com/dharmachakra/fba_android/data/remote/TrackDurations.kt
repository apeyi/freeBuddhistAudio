package com.dharmachakra.fba_android.data.remote

import com.dharmachakra.fba_android.domain.model.Talk
import com.dharmachakra.fba_android.ui.player.PlaybackMath
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import javax.inject.Inject
import javax.inject.Singleton

/**
 * A few talks have chapters with no length in FBA's data. Estimate those from the
 * audio file sizes, using a sibling chapter with a known length as the bitrate
 * reference, so progress and "time left" still add up.
 */
@Singleton
class TrackDurations @Inject constructor(private val client: OkHttpClient) {

    suspend fun fillMissing(talk: Talk): Talk {
        val missing = talk.tracks.withIndex().filter { it.value.durationSeconds <= 0 && it.value.audioUrl.isNotBlank() }
        if (missing.isEmpty()) return talk
        val reference = talk.tracks.filter { it.durationSeconds > 0 && it.audioUrl.isNotBlank() }
            .maxByOrNull { it.durationSeconds } ?: return talk
        return withContext(Dispatchers.IO) {
            val refBytes = async { contentLength(reference.audioUrl) }
            val sizes = missing.map { (i, t) -> async { i to contentLength(t.audioUrl) } }.awaitAll()
            val ref = refBytes.await()
            val updated = talk.tracks.toMutableList()
            for ((i, bytes) in sizes) {
                val seconds = PlaybackMath.estimateDurationSeconds(bytes, ref, reference.durationSeconds)
                if (seconds > 0) updated[i] = updated[i].copy(durationSeconds = seconds)
            }
            talk.copy(tracks = updated)
        }
    }

    private fun contentLength(url: String): Long = try {
        client.newCall(Request.Builder().url(url).head().build()).execute().use { r ->
            if (r.isSuccessful) r.header("Content-Length")?.toLongOrNull() ?: -1L else -1L
        }
    } catch (_: Exception) { -1L }
}
