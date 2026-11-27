package com.dharmachakra.fba_android.data.remote

import com.dharmachakra.fba_android.domain.model.SearchResult

/**
 * One page of a speaker / series / year listing for the Browse screen.
 *
 * @param apiBaseUrl  Non-blank when more pages can be fetched.
 * @param browseQueryString  The website-shaped path that addresses the list, e.g. "/browse?s=Sangharakshita".
 */
data class BrowsePage(
    val items: List<SearchResult>,
    val totalItems: Int,
    val apiBaseUrl: String,
    val browseQueryString: String,
    val title: String = "",
) {
    val hasMore: Boolean get() = items.size < totalItems
}

/** The website's URL shapes, still used as stable ids for lists and deep links. */
object BrowsePaths {
    const val SITE = "https://www.freebuddhistaudio.com"

    /** "https://www.freebuddhistaudio.com/browse?p=Adhisthana " → "/browse?p=adhisthana" */
    fun normalize(link: String): String = link.trim().removePrefix(SITE).lowercase()
}
