package com.dharmachakra.fba_android.ui.navigation

import android.net.Uri
import com.dharmachakra.fba_android.domain.model.ContentSource

object Routes {
    const val HOME = "home"
    const val EXPLORE = "explore"
    const val SEARCH = "search"
    const val DETAIL = "detail/{catNum}"
    const val DOWNLOADS = "downloads"
    const val JOIN = "join"
    const val MY_FBA = "my_fba"
    const val LOGIN = "login"
    const val SETTINGS = "settings"
    const val CONTINUE_LISTENING = "continue_listening"
    const val HISTORY = "listening_history"
    const val HELP = "help"
    const val PLAYER = "player"
    const val BROWSE_SERIES = "browse_series/{seriesName}"
    /** The transcript reader: a talk's transcript (url + catNum) or a text by id, with the search term. */
    const val TRANSCRIPT = "transcript/{transcriptUrl}?catNum={catNum}&textId={textId}&q={q}"
    const val PODCAST = "podcast/{slug}"
    const val SANGHARAKSHITA_BY_YEAR = "sangharakshita_by_year"
    const val SANGHARAKSHITA_SERIES = "sangharakshita_series"
    const val COLLECTIONS = "collections"
    const val DIGITAL_LEGACY = "digital_legacy"
    /** A list of talks/series from any [ContentSource]; `source` is [ContentSource.encode]d. */
    const val LIST = "list/{source}?title={title}"
    /** A section of the website's curated menu: `path` is "|"-joined labels, e.g. "themes". */
    const val MENU = "menu/{path}?title={title}"

    // Args are encoded with Uri.encode exactly once; Navigation Compose decodes
    // them exactly once on receipt — ViewModels must NOT decode again.
    // (URLEncoder was wrong here: it produces application/x-www-form-urlencoded
    // "+" for spaces, which Uri.decode leaves alone.)
    fun detail(catNum: String) = "detail/${Uri.encode(catNum)}"
    /** A speaker's page is a list like any other: play circles, sort chips, loading as you scroll. */
    fun browseForSpeaker(name: String) = list(ContentSource.speaker(name), name)
    fun browseForSeries(name: String) = "browse_series/${Uri.encode(name)}"
    fun transcript(url: String, catNum: String = "") =
        "transcript/${Uri.encode(url)}?catNum=${Uri.encode(catNum)}"
    fun podcast(slug: String) = "podcast/${Uri.encode(slug)}"
    /** A text from transcript search: its id and the term to highlight. */
    fun text(id: String, query: String = "") =
        "transcript/-?textId=${Uri.encode(id)}&q=${Uri.encode(query)}"
    fun list(source: ContentSource, title: String = "") =
        "list/${Uri.encode(source.encode())}?title=${Uri.encode(title)}"
    fun menu(path: List<String>, title: String = "") =
        "menu/${Uri.encode(path.joinToString("|"))}?title=${Uri.encode(title)}"

    /** Series links from talk pages / search are hrefs; resolve them to the series list. */
    fun seriesFromHref(href: String): String {
        val path = href.removePrefix("https://www.freebuddhistaudio.com")
        return if (path.startsWith("/series/details")) list(ContentSource.Series(path))
        else browseForSeries(href)
    }
}
