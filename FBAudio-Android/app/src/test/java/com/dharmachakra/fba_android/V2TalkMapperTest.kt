package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.api.infrastructure.Serializer
import com.dharmachakra.fba_android.api.models.HistoryItem
import com.dharmachakra.fba_android.data.local.RecentlyListenedEntity
import com.dharmachakra.fba_android.data.remote.api.V2TalkMapper
import com.dharmachakra.fba_android.data.repository.HistoryRepository
import com.dharmachakra.fba_android.data.repository.TalkRepository
import com.dharmachakra.fba_android.domain.model.CategoryType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import com.dharmachakra.fba_android.api.models.Talk as V2Talk

class V2TalkMapperTest {
    private fun talkJson(extra: String = "", transcript: Boolean = true) = """
        {"catNum":"01","title":"Who is the Buddha?",
         "speaker":{"name":"Sangharakshita","slug":"Sangharakshita","image":"https://x/s.jpg"},
         "year":1968,"language":"en","languageSource":"tagged","translationLanguage":null,
         "genres":["Introductory"],"series":[{"catNum":"X01","title":"Three Jewels"}],
         "blurbText":"A talk.","blurbHtml":"<p>A talk.</p>","image":null,"marqueeImage":null,
         "omOnly":false,"hasRemaster":true,"durationSeconds":null,"remasterDurationSeconds":null,
         "tracks":[
           {"id":"b2","num":2,"title":"Two","audio":{"mp3":"https://x/2.mp3","durationSeconds":null}},
           {"id":"a1","num":1,"title":"One","audio":{"mp3":"https://x/1.mp3","durationSeconds":211},
            "remaster":{"mp3":"https://x/1r.mp3","durationSeconds":212}}],
         "transcriptAvailable":$transcript,"downloads":{"mp3zip":null},"webUrl":"https://x" $extra}
    """.trimIndent()

    private fun decode(json: String) = Serializer.kotlinxSerializationJson.decodeFromString(V2Talk.serializer(), json)

    @Test
    fun mapsChaptersInOrderWithRemasters() {
        val t = V2TalkMapper.toDomain(decode(talkJson()))
        assertEquals(listOf("a1", "b2"), t.tracks.map { it.trackId })
        assertEquals("https://x/1r.mp3", t.tracks[0].remasterAudioUrl)
        assertEquals(212, t.tracks[0].remasterDurationSeconds)
        assertFalse(t.tracks[1].hasRemaster)
        assertEquals(0, t.tracks[1].durationSeconds)          // unknown length: estimated later
        assertEquals("https://x/1.mp3", t.audioUrl)
        assertEquals(211, t.durationSeconds)                  // falls back to the chapter total
        assertEquals("Sangharakshita", t.speaker)
        assertEquals("", t.imageUrl)                          // artwork falls back via ArtworkRule
        assertEquals("https://x/s.jpg", t.speakerImageUrl)
        assertEquals("", t.bannerUrl)
        assertEquals("", t.placeName)                         // "place" left out of the JSON
        assertEquals("Three Jewels", t.series)
        assertEquals("/series/details?num=X01", t.seriesHref)
    }

    /** draft.7: object fields with nothing in them are left out of the JSON altogether. */
    @Test
    fun missingObjectFieldsDecodeAsNone() {
        val v2 = decode(talkJson())
        assertNull(v2.place)
        assertNull(v2.checkpoint)
        assertNull(v2.tracks.first { it.id == "b2" }.remaster)
        assertNull(V2TalkMapper.toDomain(v2).checkpoint)
    }

    @Test
    fun checkpointIsAResumePointUnlessTheTalkIsFinished() {
        val inProgress = ""","checkpoint":{"catNum":"01","trackId":"b2","timeSeconds":40,"updatedAt":"2026-11-20T10:00:00Z","finishedAt":null}"""
        val cp = V2TalkMapper.toDomain(decode(talkJson(inProgress))).checkpoint!!
        assertEquals("b2", cp.trackId)
        assertEquals(40, cp.timeSeconds)
        val finished = ""","checkpoint":{"catNum":"01","trackId":"b2","timeSeconds":40,"updatedAt":"2026-11-20T10:00:00Z","finishedAt":"2026-11-20T10:05:00Z"}"""
        assertNull(V2TalkMapper.toDomain(decode(talkJson(finished))).checkpoint)
    }

    @Test
    fun transcriptMarkerRoundTrips() {
        val t = V2TalkMapper.toDomain(decode(talkJson()))
        assertEquals("01", V2TalkMapper.catNumFromTranscriptUrl(t.transcriptUrl))
        assertEquals("", V2TalkMapper.toDomain(decode(talkJson(transcript = false))).transcriptUrl)
        // An old website link (from a talk cached before the API) carries no catNum we trust.
        assertNull(V2TalkMapper.catNumFromTranscriptUrl("https://www.freebuddhistaudio.com/texts/read?num=001"))
    }

    @Test
    fun historyMergeKeepsTheNewerListenAndLocalProgress() {
        val item = Serializer.kotlinxSerializationJson.decodeFromString(HistoryItem.serializer(), """
            {"talk":{"kind":"talk","id":"01","title":"Who is the Buddha?","subtitle":"Sangharakshita","image":"https://x/i.jpg",
                     "year":1968,"language":"en","speaker":"Sangharakshita","place":null,"placeName":null,"omOnly":false,
                     "talkCount":null,"hasRemaster":true,"durationSeconds":3271,"webUrl":"https://x","publishedAt":null,"descriptionText":null},
             "lastListenedAt":"2026-11-20T10:00:00Z","listens":2,"action":"streamStart"}
        """.trimIndent())
        val serverMs = item.lastListenedAt.toInstant().toEpochMilli()

        val fresh = HistoryRepository.merge(null, item)
        assertEquals("01", fresh.catNum)
        assertEquals("Sangharakshita", fresh.speaker)
        assertEquals(serverMs, fresh.listenedAt)
        assertEquals(3271, fresh.totalDurationSeconds)

        val local = RecentlyListenedEntity("01", "Local title", "S", "", positionMs = 5_000, totalDurationSeconds = 100, listenedAt = serverMs + 1_000)
        val merged = HistoryRepository.merge(local, item)
        assertEquals(serverMs + 1_000, merged.listenedAt)     // the phone played it more recently
        assertEquals(5_000, merged.positionMs)
        assertEquals(100, merged.totalDurationSeconds)
        assertEquals("Local title", merged.title)

        assertEquals(serverMs, HistoryRepository.merge(local.copy(listenedAt = 1), item).listenedAt)
    }

    /** The account's talks in progress carry how long is left, which places them without fetching the talk. */
    @Test
    fun continueListeningItemsTakeTheAccountsPosition() {
        fun item(duration: String, remaining: String) = Serializer.kotlinxSerializationJson.decodeFromString(
            com.dharmachakra.fba_android.api.models.ContinueItem.serializer(), """
            {"talk":{"kind":"talk","id":"01","title":"T","subtitle":"S","image":"https://x/i.jpg","year":null,"language":"en","speaker":"S",
                     "place":null,"placeName":null,"omOnly":false,"talkCount":null,"hasRemaster":false,"durationSeconds":$duration,"webUrl":"https://x","publishedAt":null,"descriptionText":null},
             "checkpoint":{"catNum":"01","trackId":"a1","timeSeconds":30,"updatedAt":"2026-11-20T10:10:00Z","finishedAt":null},
             "remainingSeconds":$remaining}
        """.trimIndent())
        val known = item("600", "450")
        val updatedMs = known.checkpoint.updatedAt.toInstant().toEpochMilli()

        val fresh = HistoryRepository.mergeContinue(null, known)
        assertEquals("01", fresh.catNum)
        assertEquals("S", fresh.speaker)
        assertEquals(updatedMs, fresh.listenedAt)
        assertEquals(600, fresh.totalDurationSeconds)
        assertEquals(150_000L, fresh.positionMs)
        assertTrue(HistoryRepository.hasPosition(known))

        // The account's position wins over the phone's; the newer listen time is kept.
        val local = RecentlyListenedEntity("01", "Local title", "S", "", positionMs = 5_000, totalDurationSeconds = 600, listenedAt = updatedMs + 1_000)
        val merged = HistoryRepository.mergeContinue(local, known)
        assertEquals(150_000L, merged.positionMs)
        assertEquals(updatedMs + 1_000, merged.listenedAt)
        assertEquals("Local title", merged.title)

        // Length or time left unknown: the phone's position stays until the talk is looked up.
        val unknown = item("null", "null")
        assertFalse(HistoryRepository.hasPosition(unknown))
        assertEquals(5_000L, HistoryRepository.mergeContinue(local, unknown).positionMs)
        assertEquals(600, HistoryRepository.mergeContinue(local, unknown).totalDurationSeconds)
        assertFalse(HistoryRepository.hasPosition(item("600", "null")))
    }

    /** Finished on the account: it leaves Continue listening here too, unless replayed on this phone since. */
    @Test
    fun historyMergeAppliesFinishedFromTheAccount() {
        fun item(finishedAt: String?) = Serializer.kotlinxSerializationJson.decodeFromString(HistoryItem.serializer(), """
            {"talk":{"kind":"talk","id":"01","title":"T","subtitle":"S","image":null,"year":null,"language":"en","speaker":"S",
                     "place":null,"placeName":null,"omOnly":false,"talkCount":null,"hasRemaster":false,"durationSeconds":600,"webUrl":"https://x","publishedAt":null,"descriptionText":null},
             "lastListenedAt":"2026-11-20T10:00:00Z","listens":1,"action":"streamStart",
             "checkpoint":{"catNum":"01","trackId":"a1","timeSeconds":590,"updatedAt":"2026-11-20T10:10:00Z",
                           "finishedAt":${finishedAt?.let { "\"$it\"" } ?: "null"}}}
        """.trimIndent())
        val finished = item("2026-11-20T10:10:00Z")
        val finishedMs = finished.checkpoint!!.finishedAt!!.toInstant().toEpochMilli()

        assertEquals(600_000L, HistoryRepository.merge(null, finished).positionMs)
        assertTrue(com.dharmachakra.fba_android.ui.myfba.MyFbaRules.isFinished(HistoryRepository.merge(null, finished)))

        val before = RecentlyListenedEntity("01", "T", "S", "", positionMs = 30_000, totalDurationSeconds = 600, listenedAt = finishedMs - 1)
        assertEquals(600_000L, HistoryRepository.merge(before, finished).positionMs)

        // Started again on this phone after finishing elsewhere: the phone's place stands.
        val after = before.copy(listenedAt = finishedMs + 60_000)
        assertEquals(30_000L, HistoryRepository.merge(after, finished).positionMs)

        assertEquals(30_000L, HistoryRepository.merge(before, item(null)).positionMs)   // in progress: untouched here
    }

    @Test
    fun browseCategoriesAreSangharakshitaThenYears() {
        val cats = TalkRepository.browseCategories(2026)
        assertEquals(CategoryType.SANGHARAKSHITA, cats.first().type)
        assertEquals("2026", cats[1].name)
        assertEquals("2010", cats.last().name)
        assertTrue(cats[1].browseUrl.endsWith("/browse?y=2026"))
    }
}
