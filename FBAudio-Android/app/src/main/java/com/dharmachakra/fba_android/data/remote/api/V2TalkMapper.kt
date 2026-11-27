package com.dharmachakra.fba_android.data.remote.api

import com.dharmachakra.fba_android.domain.model.Checkpoint
import com.dharmachakra.fba_android.domain.model.Talk
import com.dharmachakra.fba_android.domain.model.Track
import com.dharmachakra.fba_android.api.models.Talk as V2Talk

/** Thrown when a talk is for Order members and the listener isn't signed in as one. */
class OrderOnlyException : Exception("This talk is for Order members. Sign in with your Order account to listen.")

/** Pure mapping of the v2 talk onto the app's [Talk]; unit-tested in `V2TalkMapperTest`. */
object V2TalkMapper {
    private const val API = "https://www.freebuddhistaudio.com/api/v2"

    /** A stable, non-blank marker meaning "this talk has a transcript". Fetching goes by catNum. */
    fun transcriptUrl(catNum: String) = "$API/talks/$catNum/transcript"

    /** The catNum inside a [transcriptUrl] marker, or null for anything else (e.g. an old website link). */
    fun catNumFromTranscriptUrl(url: String): String? =
        Regex("/api/v2/talks/([^/?#]+)/transcript").find(url)?.groupValues?.get(1)

    fun toDomain(t: V2Talk): Talk {
        val tracks = t.tracks.sortedBy { it.num }.map { tr ->
            Track(
                title = tr.title,
                durationSeconds = tr.audio.durationSeconds ?: 0,
                audioUrl = tr.audio.mp3,
                trackId = tr.id,
                remasterAudioUrl = tr.remaster?.mp3 ?: "",
                remasterDurationSeconds = tr.remaster?.durationSeconds ?: 0,
            )
        }
        val series = t.series.firstOrNull()
        return Talk(
            catNum = t.catNum,
            title = t.title,
            speaker = t.speaker.name,
            year = t.year ?: 0,
            genre = t.genres.firstOrNull() ?: "",
            durationSeconds = t.durationSeconds ?: tracks.sumOf { it.durationSeconds },
            imageUrl = t.image ?: "",
            audioUrl = tracks.firstOrNull()?.audioUrl ?: "",
            description = t.blurbText,
            tracks = tracks,
            transcriptUrl = if (t.transcriptAvailable) transcriptUrl(t.catNum) else "",
            series = series?.title ?: "",
            seriesHref = series?.let { "/series/details?num=${it.catNum}" } ?: "",
            omOnly = t.omOnly,
            // A finished talk starts again from the beginning, so its position isn't a resume point.
            checkpoint = t.checkpoint?.takeIf { it.finishedAt == null }?.let { Checkpoint(it.trackId, it.timeSeconds) },
            bannerUrl = t.marqueeImage ?: "",
            speakerImageUrl = t.speaker.image ?: "",
            placeName = t.place?.name ?: "",
            placeSlug = t.place?.slug ?: "",
        )
    }
}
