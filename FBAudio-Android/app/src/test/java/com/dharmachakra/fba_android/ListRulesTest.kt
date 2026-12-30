package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.ListSort
import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.ui.components.TileArt
import com.dharmachakra.fba_android.ui.components.metaLine
import com.dharmachakra.fba_android.ui.list.ListRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ListRulesTest {

    @Test
    fun `lengths read as on talk pages and unknown lengths are left out`() {
        assertNull(ListRules.lengthLabel(0))
        assertNull(ListRules.lengthLabel(-5))
        assertNull(ListRules.lengthLabel(20))
        assertEquals("1 min", ListRules.lengthLabel(45))
        assertEquals("59 min", ListRules.lengthLabel(59 * 60))
        assertEquals("90 min", ListRules.lengthLabel(90 * 60))
        assertEquals("8 hr 14 min", ListRules.lengthLabel(8 * 3600 + 14 * 60))
    }

    @Test
    fun `talk counts`() {
        assertEquals("1 talk", ListRules.talksLabel(1))
        assertEquals("7 talks", ListRules.talksLabel(7))
    }

    @Test
    fun `which lists can be sorted and how`() {
        val all = listOf(ListSort.TITLE, ListSort.NEWEST, ListSort.OLDEST, ListSort.SPEAKER)
        assertEquals(all, ListRules.sortOptions(ContentSource.NamedCollection("positive-emotion")))
        assertEquals(all, ListRules.sortOptions(ContentSource.Browse("/browse?p=Tiratanaloka_Retreat_Centre")))
        assertEquals(all, ListRules.sortOptions(ContentSource.Browse("/browse?t=audio&th=metta")))
        assertEquals(all, ListRules.sortOptions(ContentSource.Browse("/browse?lang=de")))
        // One speaker's talks: no Speaker chip.
        assertEquals(listOf(ListSort.TITLE, ListSort.NEWEST, ListSort.OLDEST), ListRules.sortOptions(ContentSource.Browse("/browse?s=Vajratara")))
        // A year, an index, a site list and a series keep their own order.
        assertEquals(emptyList<ListSort>(), ListRules.sortOptions(ContentSource.Browse("/browse?y=1979")))
        assertEquals(emptyList<ListSort>(), ListRules.sortOptions(ContentSource.Browse("/browse?cat=speakers")))
        assertEquals(emptyList<ListSort>(), ListRules.sortOptions(ContentSource.ApiCollection("latest")))
        assertEquals(emptyList<ListSort>(), ListRules.sortOptions(ContentSource.Series("/series/details?num=X06")))
        assertEquals(emptyList<ListSort>(), ListRules.sortOptions(null))
    }

    @Test
    fun `the list of all series has every sort chip and opens A to Z`() {
        for (source in listOf(ContentSource.ApiCollection("all_series", "Series"), ContentSource.Browse("/browse?cat=allSeries"))) {
            assertEquals(ListSort.entries.toList(), ListRules.sortOptions(source))
            assertEquals(ListSort.TITLE, ListRules.defaultSort(source))
        }
        assertEquals(emptyList<ListSort>(), ListRules.sortOptions(ContentSource.ApiCollection("series_latest")))
        assertEquals(emptyList<ListSort>(), ListRules.sortOptions(ContentSource.ApiCollection("speakers")))
    }

    @Test
    fun `series sort by year and speaker with ties left A to Z`() {
        fun series(id: String, speaker: String, year: Int) =
            com.dharmachakra.fba_android.domain.model.SearchResult(catNum = id, title = id, speaker = speaker, imageUrl = "", path = "/series/details?num=$id", year = year)
        val list = listOf(series("A", "Vajratara", 2015), series("B", "", 0), series("C", "\u015Aubh\u016Bti", 1967),
            series("D", "vajratara", 2024), series("E", "Subhadra", 2015))
        fun order(sort: ListSort) = ListRules.sortSeries(list, sort).joinToString("") { it.catNum }
        assertEquals("ABCDE", order(ListSort.TITLE))
        assertEquals("DAECB", order(ListSort.NEWEST))
        assertEquals("CAEDB", order(ListSort.OLDEST))
        assertEquals("ECADB", order(ListSort.SPEAKER))
    }

    @Test
    fun `lists open A to Z except a language's talks`() {
        assertEquals(ListSort.TITLE, ListRules.defaultSort(ContentSource.NamedCollection("positive-emotion")))
        assertEquals(ListSort.TITLE, ListRules.defaultSort(ContentSource.Browse("/browse?p=Adhisthana")))
        assertEquals(ListSort.NEWEST, ListRules.defaultSort(ContentSource.Browse("/browse?lang=de")))
        assertNull(ListRules.defaultSort(ContentSource.Browse("/browse?y=1979")))
        assertNull(ListRules.defaultSort(ContentSource.ApiCollection("latest")))
    }

    @Test
    fun `browse key is the parameter that names the list`() {
        assertEquals("s", ListRules.browseKey("/browse?s=Vajratara"))
        assertEquals("p", ListRules.browseKey("/browse?t=audio&p=Adhisthana"))
        assertEquals("genre", ListRules.browseKey("/browse?genre=metta"))
        assertEquals("", ListRules.browseKey("/browse"))
        assertEquals("", ListRules.browseKey("/browse?t=audio"))
    }

    @Test
    fun `series speakers show up to three names and then Various`() {
        assertEquals(listOf("Sangharakshita"), ListRules.seriesSpeakers(listOf("Sangharakshita")))
        assertEquals(listOf("Vajratara", "Satyalila", "Kalyacitta"), ListRules.seriesSpeakers(listOf("Vajratara", "Satyalila", " Kalyacitta ")))
        assertEquals(listOf("Various"), ListRules.seriesSpeakers(listOf("A", "B", "C", "D")))
        assertEquals(listOf("A"), ListRules.seriesSpeakers(listOf("A", "A", "")))
        assertEquals("More series", ListRules.moreSeriesTab(listOf("Sangharakshita")))
        assertEquals("More like this", ListRules.moreSeriesTab(listOf("Vajratara", "Satyalila")))
    }

    @Test
    fun `row lines carry the length and the talk count when known`() {
        val talk = SearchResult("LOC7132", "The Rainbow Body", "Vajratara", "", "/audio/details?num=LOC7132", year = 2026, durationSeconds = 59 * 60)
        assertEquals("Vajratara · 2026 · 59 min", talk.metaLine())
        assertEquals("Vajratara · 2026", talk.copy(durationSeconds = 0).metaLine())
        val series = SearchResult("X06", "Aspects of Buddhist Psychology", "Sangharakshita", "", "/series/details?num=X06", year = 1967, talkCount = 7)
        assertEquals("Series · Sangharakshita · 7 talks · 1967", series.metaLine())
        val place = SearchResult("Adhisthana", "Adhisthana", "", "", "/browse?p=Adhisthana", talkCount = 212)
        assertEquals("212 talks", place.metaLine())
    }

    @Test
    fun `a collection keeps one place in the rainbow on every phone`() {
        assertEquals(TileArt.startFor("positive-emotion"), TileArt.startFor("Positive-Emotion"))
        assertEquals(3, TileArt.startFor("positive-emotion"))
        assertEquals(7, TileArt.startFor(""))
        // Sub-collection tiles step on from their parent's place, so neighbours never share a set.
        assertEquals(TileArt.rainbow[3], TileArt.childColors("positive-emotion", 0))
        assertEquals(TileArt.rainbow[4], TileArt.childColors("positive-emotion", 1))
        assertEquals(TileArt.rainbow[2], TileArt.childColors("positive-emotion", 9))
        assertEquals(true, (0..9).contains(TileArt.startFor("meditation-mindfulness")))
    }

    @Test
    fun `a list's count is named after what it lists`() {
        assertEquals("739 speakers", ListRules.countLabel(ContentSource.ApiCollection("speakers"), 739))
        assertEquals("39 series", ListRules.countLabel(ContentSource.ApiCollection("series_sangharakshita"), 39))
        assertEquals("1 series", ListRules.countLabel(ContentSource.ApiCollection("all_series"), 1))
        assertEquals("58 years", ListRules.countLabel(ContentSource.ApiCollection("years"), 58))
        assertEquals("1 place", ListRules.countLabel(ContentSource.ApiCollection("places"), 1))
        assertEquals("24 talks", ListRules.countLabel(ContentSource.ApiCollection("latest"), 24))
        assertEquals("7 talks", ListRules.countLabel(ContentSource.Browse("/browse?y=2014"), 7))
    }

    @Test
    fun `a series download says how far it is`() {
        assertEquals("Download", ListRules.seriesDownloadLabel(7, 0, busy = false))
        assertEquals("0 of 7", ListRules.seriesDownloadLabel(7, 0, busy = true))
        assertEquals("Download", ListRules.seriesDownloadLabel(7, 3, busy = false))
        assertEquals("Downloaded", ListRules.seriesDownloadLabel(7, 7, busy = false))
        assertEquals("Download", ListRules.seriesDownloadLabel(0, 0, busy = false))
    }
}
