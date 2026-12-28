package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.domain.PodcastRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PodcastRulesTest {

    @Test
    fun `episodes have ids of their own`() {
        assertEquals("pod:43712384", PodcastRules.talkId("43712384"))
        assertTrue(PodcastRules.isEpisode("pod:43712384"))
        assertFalse(PodcastRules.isEpisode("LOC3505"))
        assertFalse(PodcastRules.isEpisode("87"))
        assertEquals("43712384", PodcastRules.episodeId("pod:43712384"))
    }

    @Test
    fun `dates leave the year out for this year's episodes`() {
        assertEquals("5 Dec", PodcastRules.dateLabel("2026-12-05T04:00Z", 2026))
        assertEquals("5 Jul 2021", PodcastRules.dateLabel("2021-07-05T04:00:00Z", 2026))
        assertEquals("", PodcastRules.dateLabel("", 2026))
        assertEquals("", PodcastRules.dateLabel("2026-13-05", 2026))
    }

    @Test
    fun `the details line leaves out what is missing`() {
        assertEquals("Shraddhasiddhi · 31 Oct · 58 min", PodcastRules.metaLine("Shraddhasiddhi", "2026-10-31T04:00Z", "58 min", 2026))
        assertEquals("17 Oct · 88 min", PodcastRules.metaLine("", "2026-10-17T04:00Z", "88 min", 2026))
        assertEquals("Prakasha", PodcastRules.metaLine("Prakasha", "", null, 2026))
    }

    @Test
    fun `descriptions lose the feed's standing lines`() {
        val text = "Vessantara explores one idea.\n\nA second paragraph.\n\nHelp us keep FBA Podcasts free for everyone! Donate now\n\n" +
            "Subscribe to the FBA podcast: A full, curated, quality Dharma talk, every week.\n\nApple Podcasts | Spotify | YouTube"
        assertEquals("Vessantara explores one idea.\n\nA second paragraph.", PodcastRules.cleanDescription(text))
        assertEquals("Just this.", PodcastRules.cleanDescription("Just this."))
    }

    @Test
    fun `a search result's description is one run of text`() {
        assertEquals("One two Three", PodcastRules.rowDescription("One\r\ntwo\n\n  Three \n\nSubscribe to Dharmabytes: twice a week"))
        assertEquals("", PodcastRules.rowDescription(""))
    }

    @Test
    fun `sharing an episode gives the podcasts page, a talk its own page`() {
        assertEquals("https://www.freebuddhistaudio.com/community/podcasts", PodcastRules.shareUrl("pod:43712384"))
        assertEquals("https://www.freebuddhistaudio.com/audio/details?num=LOC3505", PodcastRules.shareUrl("LOC3505"))
    }
}
