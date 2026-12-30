package com.dharmachakra.fba_android.ui.list

import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.ListSort
import com.dharmachakra.fba_android.domain.model.SearchResult
import java.text.Normalizer

/** Pure rules for list and series pages: lengths, sort chips, speaker lines. */
object ListRules {

    /** Series shown on the "More series" tab before "See all series by ...". */
    const val MORE_SERIES_SHOWN = 8

    /** "59 min", "90 min", "8 hr 14 min" (as on talk pages); null when the length is not known. */
    fun lengthLabel(seconds: Int): String? =
        if (seconds < 30) null else com.dharmachakra.fba_android.ui.detail.lengthLabel(seconds)

    /** "7 talks", "1 talk". */
    fun talksLabel(count: Int): String = if (count == 1) "1 talk" else "$count talks"

    /** The count under a list's title, named after what it lists: "739 speakers", "39 series", "24 talks". */
    fun countLabel(source: ContentSource?, count: Int): String {
        val type = (source as? ContentSource.ApiCollection)?.type ?: return talksLabel(count)
        return when {
            type == "speakers" -> if (count == 1) "1 speaker" else "$count speakers"
            type == "places" -> if (count == 1) "1 place" else "$count places"
            type == "years" -> if (count == 1) "1 year" else "$count years"
            type == "all_series" || type.startsWith("series") -> "$count series"
            else -> talksLabel(count)
        }
    }

    /** A series' download button: "Download", "2 of 7" while its talks arrive, then "Downloaded". */
    fun seriesDownloadLabel(total: Int, done: Int, busy: Boolean): String = when {
        total > 0 && done >= total -> "Downloaded"
        busy -> "$done of $total"
        else -> "Download"
    }

    /** The sort chips a list offers, in order; empty when the list cannot be sorted. */
    fun sortOptions(source: ContentSource?): List<ListSort> = when (source) {
        is ContentSource.NamedCollection -> ListSort.entries
        is ContentSource.Browse -> when (browseKey(source.path)) {
            // One speaker's talks: sorting by speaker would do nothing.
            "s" -> listOf(ListSort.TITLE, ListSort.NEWEST, ListSort.OLDEST)
            "p", "th", "genre", "lang" -> ListSort.entries
            "cat" -> if (isAllSeries(source)) ListSort.entries else emptyList()
            else -> emptyList()
        }
        is ContentSource.ApiCollection -> if (isAllSeries(source)) ListSort.entries else emptyList()
        else -> emptyList()
    }

    /** The list of every series, from a tile or from the menu (`/browse?cat=allSeries`). */
    fun isAllSeries(source: ContentSource?): Boolean {
        val type = when (source) {
            is ContentSource.ApiCollection -> source.type
            is ContentSource.Browse -> Regex("[?&]cat=([^&]+)").find(source.path)?.groupValues?.get(1)
            else -> null
        }
        return type?.lowercase()?.replace("_", "") == "allseries"
    }

    /**
     * The whole list of series in the order of a chip. FBA's API only gives it A to Z, so the app
     * sorts it: years as on the talk lists (series without a year last), speakers A to Z with
     * unnamed ones last. Series that tie stay A to Z.
     */
    fun sortSeries(aToZ: List<SearchResult>, sort: ListSort): List<SearchResult> = when (sort) {
        ListSort.TITLE -> aToZ
        ListSort.NEWEST -> aToZ.sortedByDescending { it.year }
        ListSort.OLDEST -> aToZ.sortedBy { if (it.year > 0) it.year else Int.MAX_VALUE }
        ListSort.SPEAKER -> aToZ.sortedWith(compareBy({ it.speaker.isBlank() }, { plainName(it.speaker) }))
    }

    /** A name to sort by: no accents, no capitals ("Śubhūti" next to "Subhuti"). */
    private fun plainName(name: String): String =
        Normalizer.normalize(name.trim(), Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase()

    /** The chip selected when a list opens: A to Z, except a language's talks (newest first). */
    fun defaultSort(source: ContentSource?): ListSort? {
        val options = sortOptions(source)
        if (options.isEmpty()) return null
        return if (source is ContentSource.Browse && browseKey(source.path) == "lang") ListSort.NEWEST else ListSort.TITLE
    }

    /** Which kind of browse listing a path is: "s", "p", "th", "genre", "lang", "y", "cat" or "". */
    fun browseKey(path: String): String {
        val query = path.substringAfter('?', "")
        for (key in listOf("s", "p", "th", "genre", "lang", "y", "cat")) {
            if (Regex("(?:^|&)$key=[^&]+").containsMatchIn(query)) return key
        }
        return ""
    }

    /** Names shown under a series title: up to three, each its own link; four or more read "Various". */
    fun seriesSpeakers(names: List<String>): List<String> {
        val clean = names.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        return if (clean.size > 3) listOf("Various") else clean
    }

    /** The "More series" tab's name: "More like this" when a series has several speakers. */
    fun moreSeriesTab(speakers: List<String>): String =
        if (speakers.map { it.trim() }.filter { it.isNotEmpty() }.distinct().size > 1) "More like this" else "More series"
}
