package com.dharmachakra.fba_android.data.repository

import com.dharmachakra.fba_android.domain.model.Podcast
import com.dharmachakra.fba_android.domain.model.PodcastEpisode
import com.dharmachakra.fba_android.data.local.AppSettings
import com.dharmachakra.fba_android.data.local.ContentCache
import com.dharmachakra.fba_android.data.remote.BrowsePaths
import com.dharmachakra.fba_android.data.remote.SiteMenuParser
import com.dharmachakra.fba_android.domain.FuzzyMatch
import com.dharmachakra.fba_android.domain.LanguageFilter
import com.dharmachakra.fba_android.domain.TalkLanguages
import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.DigitalLegacy
import com.dharmachakra.fba_android.domain.model.ListPage
import com.dharmachakra.fba_android.domain.model.MenuNode
import com.dharmachakra.fba_android.domain.model.SearchResult
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import javax.inject.Inject

/**
 * Website content beyond single talks: the curated menu, collections, series,
 * Digital Legacy. Cached on disk (24 h) so Home/Collections open offline; when
 * the network fails a stale cache entry is still returned.
 */
class ContentRepository @Inject constructor(
    private val v2: com.dharmachakra.fba_android.data.remote.api.V2Catalogue,
    private val cache: ContentCache,
    private val settings: AppSettings,
) {
    private var menuMemo: List<MenuNode>? = null
    private val menuMutex = Mutex()
    private val pageMemo = LinkedHashMap<String, ListPage>(32, 0.75f, true)

    private class MenuEnvelope(val nodes: List<MenuNode> = emptyList())

    /** The full curated menu (not language-filtered). */
    suspend fun getMenu(forceRefresh: Boolean = false): List<MenuNode> = menuMutex.withLock {
        if (!forceRefresh) menuMemo?.let { return it }
        val cached = cache.get("menu", MenuEnvelope::class.java)
        if (!forceRefresh && cached != null && cached.second && cached.first.nodes.isNotEmpty()) {
            menuMemo = cached.first.nodes
            return cached.first.nodes
        }
        try {
            val fresh = v2.getMenu()
            if (fresh.isNotEmpty()) {
                menuMemo = fresh
                cache.put("menu", MenuEnvelope(fresh))
                return fresh
            }
        } catch (e: Exception) {
            if (cached == null || cached.first.nodes.isEmpty()) throw e
        }
        val stale = cached?.first?.nodes ?: emptyList()
        menuMemo = stale.takeIf { it.isNotEmpty() }
        stale
    }

    /** A top-level menu section ("themes", "people", "places", "collections") filtered for the language setting. */
    suspend fun getSection(label: String): List<MenuNode> {
        val section = SiteMenuParser.section(getMenu(), label) ?: return emptyList()
        return LanguageFilter.filterMenu(section.children, settings.englishOnly.value)
    }

    /** Children of a nested menu path, e.g. ["collections", "meditation & mindfulness"]. */
    suspend fun getNodeChildren(path: List<String>): List<MenuNode> {
        var nodes = getMenu()
        for (label in path) {
            nodes = nodes.firstOrNull { it.label.equals(label, ignoreCase = true) }?.children ?: return emptyList()
        }
        return LanguageFilter.filterMenu(nodes, settings.englishOnly.value)
    }

    /** Curated collections for the Collections grid. */
    suspend fun getCollectionTiles(): List<MenuNode> =
        LanguageFilter.filterMenu(SiteMenuParser.collectionTiles(getMenu()), settings.englishOnly.value)

    /** Load one page of a source. Page 1 of each source is cached for offline use. */
    suspend fun getPage(
        source: ContentSource, page: Int, previous: ListPage? = null,
        sort: com.dharmachakra.fba_android.domain.model.ListSort? = null,
    ): ListPage {
        // The site lists FBA filters by language take the Talk languages setting; the rest are
        // only thinned here, by FBA's own markers, while English alone is ticked.
        val serverFiltered = TalkLanguages.appliesTo(listType(source))
        val languages = if (serverFiltered) talkLanguagesParam() else null
        val key = "page:${source.encode()}:$page" + (sort?.let { ":${it.api}" } ?: "") +
            (languages?.let { ":l=${it.joinToString(",")}" } ?: "")
        if (page == 1) synchronized(pageMemo) { pageMemo[key] }?.let { return if (serverFiltered) it else applyLanguage(it) }

        // Catalogue lists, collections, browse listings and series now come from
        // /api/v2 (V2Catalogue), mapped back onto ListPage. `previous` (the v1
        // browse paging cursor) is no longer needed — v2 pages by page number.
        val fetch: suspend () -> ListPage = { v2.getPage(source, page, sort, languages) }

        val result = if (page == 1) {
            val cached = cache.get(key, ListPage::class.java)
            if (cached != null && cached.second) cached.first
            else try {
                fetch().also { cache.put(key, it) }
            } catch (e: Exception) {
                cached?.first ?: throw e
            }
        } else fetch()

        if (page == 1) synchronized(pageMemo) {
            if (pageMemo.size >= 40) pageMemo.remove(pageMemo.keys.first())
            pageMemo[key] = result
        }
        return if (serverFiltered) result else applyLanguage(result)
    }

    /** "latest", "popular", ... for a site list (also when reached as `/browse?cat=`); "" otherwise. */
    private fun listType(source: ContentSource): String = when (source) {
        is ContentSource.ApiCollection -> source.type
        is ContentSource.Browse -> Regex("[?&]cat=([^&]+)").find(source.path)?.groupValues?.get(1) ?: ""
        else -> ""
    }

    /** The Talk languages setting as the API's `languages` value; null = every language. */
    suspend fun talkLanguagesParam(): List<String>? {
        val selected = settings.talkLanguages.value
        if (selected.isEmpty()) return null
        return TalkLanguages.param(selected, getLanguages().map { it.code }.toSet())
    }

    private suspend fun applyLanguage(page: ListPage): ListPage {
        if (!settings.englishOnly.value) return page
        val menu = try { getMenu() } catch (_: Exception) { emptyList() }
        val filtered = LanguageFilter.filterItems(
            page.items, true,
            LanguageFilter.nonEnglishSpeakers(menu),
            LanguageFilter.nonEnglishCentres(menu),
        )
        return page.copy(items = filtered)
    }

    /** Language-filter any list (e.g. search results). */
    suspend fun filterForLanguage(items: List<SearchResult>): List<SearchResult> {
        if (!settings.englishOnly.value) return items
        val menu = try { getMenu() } catch (_: Exception) { emptyList() }
        return LanguageFilter.filterItems(
            items, true, LanguageFilter.nonEnglishSpeakers(menu), LanguageFilter.nonEnglishCentres(menu),
        )
    }

    private class ResultList(val items: List<SearchResult> = emptyList())

    /** A speaker's series, most recent first, cached like the other lists. Empty on failure. */
    suspend fun getSpeakerSeries(slug: String): List<SearchResult> {
        if (slug.isBlank()) return emptyList()
        val key = "speaker_series:$slug"
        val cached = cache.get(key, ResultList::class.java)
        if (cached != null && cached.second) return cached.first.items
        return try {
            v2.getSpeakerSeries(slug).also { cache.put(key, ResultList(it)) }
        } catch (_: Exception) {
            cached?.first?.items ?: emptyList()
        }
    }

    private class PodcastList(val items: List<Podcast> = emptyList())
    private class EpisodeList(val items: List<PodcastEpisode> = emptyList())

    /** FBA's podcasts, cached. Empty on failure. */
    suspend fun getPodcasts(): List<Podcast> {
        val cached = cache.get("podcasts", PodcastList::class.java)
        if (cached != null && cached.second) return cached.first.items
        return try {
            v2.getPodcasts().also { cache.put("podcasts", PodcastList(it)) }
        } catch (_: Exception) {
            cached?.first?.items ?: emptyList()
        }
    }

    /** A podcast's episodes, newest first. The first page is cached for an hour or so with the other lists. */
    suspend fun getEpisodes(slug: String, page: Int = 1): List<PodcastEpisode> {
        if (page > 1) return v2.getEpisodes(slug, page)
        val key = "podcast:$slug"
        val cached = cache.get(key, EpisodeList::class.java)
        if (cached != null && cached.second) return cached.first.items
        return try {
            v2.getEpisodes(slug, 1).also { cache.put(key, EpisodeList(it)) }
        } catch (e: Exception) {
            cached?.first?.items ?: throw e
        }
    }

    /** Every curated collection, A to Z (the app's Themes), cached. Empty on failure. */
    suspend fun getCollections(): List<SearchResult> {
        val cached = cache.get("collections", ResultList::class.java)
        if (cached != null && cached.second) return cached.first.items
        return try {
            v2.getCollections().also { cache.put("collections", ResultList(it)) }
        } catch (_: Exception) {
            cached?.first?.items ?: emptyList()
        }
    }

    private class ImageMap(val images: Map<String, String> = emptyMap())

    /**
     * Images for the curated People / Places lists, taken from FBA's speaker and
     * place indexes (keyed by normalized browse path). Cached; empty on failure.
     */
    suspend fun getIndexImages(type: String): Map<String, String> {
        val key = "images:$type"
        val cached = cache.get(key, ImageMap::class.java)
        if (cached != null && cached.second) return cached.first.images
        return try {
            v2.getIndexImages(type).also { cache.put(key, ImageMap(it)) }
        } catch (_: Exception) {
            cached?.first?.images ?: emptyMap()
        }
    }

    private class EntryList(val items: List<SearchResult> = emptyList())

    /**
     * All speakers or places as browse links (cached daily). Not language-filtered:
     * these are navigation targets matched by name — someone typing "Valencia"
     * wants Valencia regardless of the English-only setting.
     */
    suspend fun getIndexEntries(type: String): List<SearchResult> {
        val key = "index:$type"
        val cached = cache.get(key, EntryList::class.java)
        return if (cached != null && cached.second) cached.first.items else try {
            v2.getIndexEntries(type).also { cache.put(key, EntryList(it)) }
        } catch (_: Exception) {
            cached?.first?.items ?: emptyList()
        }
    }

    /**
     * Index entries plus FBA's curated menu entries for the same section (People /
     * Places), so labels like "talks from east london (lbc)" or "birmingham
     * (england)" are searchable too. Deduplicated by browse path.
     */
    private suspend fun nameEntries(type: String, section: String): List<SearchResult> {
        val index = getIndexEntries(type)
        val byPath = index.associateBy { BrowsePaths.normalize(it.path) }.toMutableMap()
        val menu = try { getMenu() } catch (_: Exception) { emptyList() }
        fun visit(node: MenuNode) {
            val source = node.toSource()
            val path = when (source) {
                is ContentSource.Browse -> source.path
                is ContentSource.NamedCollection -> "/collection/${source.slug}"
                else -> null
            }
            if (path != null) {
                val key = BrowsePaths.normalize(path)
                val existing = byPath[key]
                val label = node.label.replaceFirstChar { it.uppercase() }
                byPath[key] = if (existing != null) {
                    // Keep the index entry (has the image) but make the curated label searchable too
                    if (existing.title.equals(label, ignoreCase = true)) existing else existing.copy(centre = label)
                } else {
                    SearchResult(catNum = path, title = label, speaker = "", imageUrl = "", path = path)
                }
            }
            node.children.forEach { visit(it) }
        }
        SiteMenuParser.section(menu, section)?.children?.forEach { visit(it) }
        return byPath.values.toList()
    }

    /** Curated collections + themes as `/collection/` links (for search). */
    suspend fun getCollectionEntries(): List<SearchResult> {
        val menu = try { getMenu() } catch (_: Exception) { return emptyList() }
        val nodes = SiteMenuParser.collectionTiles(menu) +
            (SiteMenuParser.section(menu, "themes")?.children ?: emptyList()).filter { it.collectionSlug != null }
        return LanguageFilter.filterMenu(nodes, settings.englishOnly.value)
            .distinctBy { it.collectionSlug }
            .map { SearchResult(catNum = it.collectionSlug ?: it.label, title = it.label, speaker = "", imageUrl = "", path = "/collection/${it.collectionSlug}") }
    }

    /** Speakers, places and collections whose name contains the query (for the search screen). */
    data class NameMatches(val speakers: List<SearchResult>, val places: List<SearchResult>, val collections: List<SearchResult>)

    suspend fun matchNames(query: String): NameMatches {
        val q = query.trim().lowercase()
        if (q.length < 2) return NameMatches(emptyList(), emptyList(), emptyList())
        // `centre` temporarily carries the curated label for index entries (see nameEntries).
        // Typo-tolerant, like the site's own talk search ("adhistana" → Adhisthana).
        fun List<SearchResult>.matching() = filter { FuzzyMatch.matches(q, it.title) || FuzzyMatch.matches(q, it.centre) }
            .map { it.copy(centre = "") }
            .sortedWith(compareBy({ !it.title.lowercase().contains(q) }, { it.title.lowercase() }))
            .take(20)
        return NameMatches(
            speakers = nameEntries("speakers", "people").matching(),
            places = nameEntries("places", "places").matching(),
            collections = getCollectionEntries().matching(),
        )
    }

    /** Home carousel posts (cached like the other site content). */
    suspend fun getFeatured(): List<com.dharmachakra.fba_android.domain.model.Featured> {
        val cached = cache.get("featured2", FeaturedList::class.java)
        if (cached != null && cached.second) return cached.first.items
        return try {
            v2.getFeatured().also { cache.put("featured2", FeaturedList(it)) }
        } catch (_: Exception) {
            cached?.first?.items ?: emptyList()
        }
    }

    data class FeaturedList(val items: List<com.dharmachakra.fba_android.domain.model.Featured>)

    data class HomeSections(val sections: Map<String, List<SearchResult>>)

    /** /home sections (speakers, places, ...) for Explore, cached. */
    suspend fun getHomeSections(): Map<String, List<SearchResult>> {
        val cached = cache.get("home_sections", HomeSections::class.java)
        if (cached != null && cached.second) return cached.first.sections
        return try {
            v2.getHomeSections().also { cache.put("home_sections", HomeSections(it)) }
        } catch (_: Exception) {
            cached?.first?.sections ?: emptyMap()
        }
    }

    data class Languages(val items: List<com.dharmachakra.fba_android.data.remote.api.V2Catalogue.LanguageEntry>)

    suspend fun getLanguages(): List<com.dharmachakra.fba_android.data.remote.api.V2Catalogue.LanguageEntry> {
        val cached = cache.get("languages", Languages::class.java)
        if (cached != null && cached.second) return cached.first.items
        return try {
            v2.getLanguages().also { cache.put("languages", Languages(it)) }
        } catch (_: Exception) {
            cached?.first?.items ?: emptyList()
        }
    }

    suspend fun getDigitalLegacy(): DigitalLegacy? {
        val cached = cache.get("digital_legacy", DigitalLegacy::class.java)
        if (cached != null && cached.second) return cached.first
        return try {
            v2.getDigitalLegacy().also { cache.put("digital_legacy", it) }
        } catch (e: Exception) {
            cached?.first
        }
    }

    /** Signed in or out: what FBA returns has changed (Order-only content), so forget every cached copy. */
    suspend fun onSessionChanged() {
        menuMutex.withLock { menuMemo = null }
        invalidateMemo()
        cache.clear()
    }

    /** Drop in-memory page copies (e.g. after the language setting changes). */
    fun invalidateMemo() {
        synchronized(pageMemo) { pageMemo.clear() }
    }
}
