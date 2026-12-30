package com.dharmachakra.fba_android.data.remote.api

import com.dharmachakra.fba_android.api.apis.CatalogueApi
import com.dharmachakra.fba_android.api.apis.PodcastsApi
import com.dharmachakra.fba_android.api.apis.SearchApi
import com.dharmachakra.fba_android.domain.PodcastRules
import com.dharmachakra.fba_android.domain.model.Podcast
import com.dharmachakra.fba_android.domain.model.PodcastEpisode
import com.dharmachakra.fba_android.api.apis.ServiceApi
import com.dharmachakra.fba_android.api.models.CollectionPage
import com.dharmachakra.fba_android.api.models.ListItem
import com.dharmachakra.fba_android.api.models.ListItemKind
import com.dharmachakra.fba_android.api.models.ListItemPage
import com.dharmachakra.fba_android.api.models.ListKind
import com.dharmachakra.fba_android.api.models.MenuNodeKind
import com.dharmachakra.fba_android.api.models.SearchKind
import com.dharmachakra.fba_android.api.models.Series
import com.dharmachakra.fba_android.api.models.TalkSort
import com.dharmachakra.fba_android.domain.model.ListSort
import com.dharmachakra.fba_android.ui.list.ListRules
import com.dharmachakra.fba_android.domain.TalkLanguages
import com.dharmachakra.fba_android.domain.TranscriptText
import com.dharmachakra.fba_android.domain.model.TranscriptDoc
import com.dharmachakra.fba_android.domain.model.TranscriptHit
import com.dharmachakra.fba_android.api.models.TranscriptFormat
import com.dharmachakra.fba_android.api.infrastructure.ClientException
import com.dharmachakra.fba_android.domain.model.Talk
import com.dharmachakra.fba_android.data.remote.BrowsePaths
import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.DigitalLegacy
import com.dharmachakra.fba_android.domain.model.ListPage
import com.dharmachakra.fba_android.domain.model.MenuNode
import com.dharmachakra.fba_android.domain.model.SearchResult
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.net.URLDecoder
import javax.inject.Inject
import javax.inject.Singleton
import com.dharmachakra.fba_android.api.models.MenuNode as V2MenuNode

/**
 * Reads the website catalogue from `/api/v2` via the generated client and maps
 * the v2 models back onto the app's existing domain shapes (`ListPage`,
 * `SearchResult`, `MenuNode`, `DigitalLegacy`), so the screens and their routing
 * (`ContentSource`) are unchanged — only the data source moved off the scraper.
 * Requests carry the bearer token when signed in, so Order members get Order-only
 * content and each talk carries the account's saved position.
 */
@Singleton
class V2Catalogue @Inject constructor(
    private val catalogue: CatalogueApi,
    private val service: ServiceApi,
    private val search: SearchApi,
    private val podcasts: PodcastsApi,
) {
    // ---- lists / collections / browse / series -----------------------------

    suspend fun getPage(
        source: ContentSource, page: Int, sort: ListSort? = null, languages: List<String>? = null,
    ): ListPage = withContext(Dispatchers.IO) {
        if (sort != null && sort != ListSort.TITLE && ListRules.isAllSeries(source)) return@withContext allSeries(source, sort)
        when (source) {
            is ContentSource.ApiCollection -> apiCollection(source, page, languages = languages)
            is ContentSource.NamedCollection ->
                catalogue.getCollection(source.slug, sort = sort.toApi(), page = page, pageSize = PAGE).toListPage()
            is ContentSource.Browse -> browse(source.path, page, sort.toApi(), languages)
            is ContentSource.Series -> catalogue.getSeries(extractNum(source.path)).toListPage()
        }
    }

    /** Every series in one page, in an order the API doesn't offer for this list. */
    private fun allSeries(source: ContentSource, sort: ListSort): ListPage {
        val title = (source as? ContentSource.ApiCollection)?.title
        val first = catalogue.getList(ListKind.ALL_SERIES, page = 1, pageSize = 100)
        val rest = (2..first.paging.totalPages).flatMap { catalogue.getList(ListKind.ALL_SERIES, page = it, pageSize = 100).items }
        val all = (first.items + rest).map { it.toSearchResult() }.distinctBy { it.catNum }
        // Numbered as the last page: there is nothing more to load.
        val lastPage = (all.size + PAGE - 1) / PAGE
        return first.toListPage(title).copy(items = ListRules.sortSeries(all, sort), totalItems = all.size, page = lastPage)
    }

    /** A speaker's series, most recent first (the series page's "More series" tab). */
    suspend fun getSpeakerSeries(slug: String): List<SearchResult> = withContext(Dispatchers.IO) {
        catalogue.listSpeakerSeries(slug, page = 1, pageSize = 100).items.map { it.toSearchResult() }
    }

    /** Every curated collection, A to Z (the app's Themes). */
    suspend fun getCollections(): List<SearchResult> = withContext(Dispatchers.IO) {
        catalogue.listCollections(null, 1, INDEX_PAGE).items.map { it.toSearchResult() }
    }

    private fun ListSort?.toApi(): TalkSort? = when (this) {
        ListSort.TITLE -> TalkSort.TITLE
        ListSort.NEWEST -> TalkSort.NEWEST
        ListSort.OLDEST -> TalkSort.OLDEST
        ListSort.SPEAKER -> TalkSort.SPEAKER
        null -> null
    }

    private fun apiCollection(
        source: ContentSource.ApiCollection, page: Int, pageSize: Int = PAGE, languages: List<String>? = null,
    ): ListPage {
        listKindFor(source.type)?.let { kind ->
            // `languages` is only valid on the lists FBA filters by language.
            val langs = languages?.takeIf { TalkLanguages.appliesTo(source.type) }
            return catalogue.getList(kind, languages = langs, page = page, pageSize = pageSize).toListPage(source.title)
        }
        val index = indexPage(source.type, page, pageSize)
        return index?.toListPage(source.title) ?: ListPage(emptyList(), 0, page, source.title)
    }

    private fun indexPage(type: String, page: Int, pageSize: Int): ListItemPage? =
        when (type.lowercase().replace("_", "")) {
            "speakers" -> catalogue.listSpeakers(null, page, pageSize)
            "places" -> catalogue.listPlaces(null, page, pageSize)
            "years" -> catalogue.listYears(page, pageSize)
            "themes" -> catalogue.listThemes(page, pageSize)
            "genres" -> catalogue.listGenres(null, page, pageSize)
            else -> null
        }

    private fun browse(path: String, page: Int, sort: TalkSort? = null, languages: List<String>? = null): ListPage {
        val q = path.substringAfter('?', "")
        fun param(k: String): String? =
            Regex("(?:^|&)$k=([^&]*)").find(q)?.groupValues?.get(1)
                ?.let { runCatching { URLDecoder.decode(it, "UTF-8") }.getOrDefault(it) }
                ?.takeIf { it.isNotBlank() }
        return when {
            param("s") != null -> catalogue.listSpeakerTalks(param("s")!!, sort = sort, page = page, pageSize = PAGE).toListPage()
            param("p") != null -> catalogue.listPlaceTalks(param("p")!!, sort = sort, page = page, pageSize = PAGE).toListPage()
            param("th") != null -> catalogue.listThemeTalks(param("th")!!, sort = sort, page = page, pageSize = PAGE).toListPage()
            param("genre") != null -> catalogue.listGenreTalks(param("genre")!!, sort = sort, page = page, pageSize = PAGE).toListPage()
            param("lang") != null -> catalogue.listLanguageTalks(param("lang")!!, sort = sort, page = page, pageSize = PAGE).toListPage()
            param("y") != null -> param("y")!!.toIntOrNull()?.let { catalogue.listYearTalks(it, page = page, pageSize = PAGE).toListPage() }
                ?: ListPage(emptyList(), 0, page)
            param("cat") != null -> apiCollection(ContentSource.ApiCollection(param("cat")!!), page, languages = languages)
            else -> ListPage(emptyList(), 0, page)
        }
    }

    // ---- talk + transcript -------------------------------------------------

    /** A talk with its chapters; null when FBA has no such talk. Throws [OrderOnlyException] on Order-only talks. */
    suspend fun getTalk(catNum: String): Talk? = withContext(Dispatchers.IO) {
        try {
            V2TalkMapper.toDomain(catalogue.getTalk(catNum))
        } catch (e: ClientException) {
            when (e.statusCode) {
                404 -> null
                403 -> throw OrderOnlyException()
                else -> throw e
            }
        }
    }

    /** A talk's transcript as plain text with paragraph breaks. */
    suspend fun getTranscriptText(catNum: String): String = withContext(Dispatchers.IO) {
        try {
            catalogue.getTranscript(catNum, format = TranscriptFormat.TEXT).content
        } catch (e: ClientException) {
            if (e.statusCode == 403) throw OrderOnlyException() else throw e
        }
    }

    /**
     * A transcript for the reader, with [query]'s matches marked. [textId] is a text's own id
     * (from transcript search); without one, the transcript of talk [catNum] is fetched.
     */
    suspend fun getTranscriptDoc(textId: String, catNum: String, query: String?): TranscriptDoc = withContext(Dispatchers.IO) {
        val q = query?.trim()?.takeIf { it.isNotEmpty() }
        try {
            val t = if (textId.isNotBlank()) catalogue.getText(textId, format = TranscriptFormat.HTML, q = q)
                    else catalogue.getTranscript(catNum, format = TranscriptFormat.HTML, q = q)
            TranscriptDoc(
                id = t.id,
                title = t.title,
                speaker = t.speaker?.name ?: t.author ?: "",
                speakerImageUrl = t.speaker?.image ?: "",
                kindLabel = TranscriptText.kindLabel(t.kind.value),
                paragraphs = TranscriptText.parse(t.content),
                pdfUrl = t.pdfUrl ?: "",
                webUrl = t.webUrl,
                talkCatNum = t.talk?.id ?: "",
                language = t.talk?.language ?: "",
            )
        } catch (e: ClientException) {
            if (e.statusCode == 403) throw OrderOnlyException() else throw e
        }
    }

    // ---- menu --------------------------------------------------------------

    suspend fun getMenu(): List<MenuNode> = withContext(Dispatchers.IO) {
        service.getMenu().items.map { it.toDomainNode() }
    }

    /** Synthesise the domain MenuNode's `link` from the v2 kind/target so the
     *  existing MenuNode.toSource()/collectionSlug/isExternal keep working. */
    private fun V2MenuNode.toDomainNode(): MenuNode =
        MenuNode(label = label, link = menuLink(kind, target, webUrl), om = omOnly, children = children.map { it.toDomainNode() })

    // ---- indexes (for the People/Places lists + fuzzy search) --------------

    /** Whole speaker/place/… index in one call (used for A–Z lists and local fuzzy matching). */
    suspend fun getIndexEntries(type: String): List<SearchResult> = withContext(Dispatchers.IO) {
        (indexPage(type, 1, INDEX_PAGE)?.items ?: emptyList()).map { it.toSearchResult() }
    }

    /** Index name → image, keyed by normalized browse path (matches the menu nodes). */
    suspend fun getIndexImages(type: String): Map<String, String> = withContext(Dispatchers.IO) {
        (indexPage(type, 1, INDEX_PAGE)?.items ?: emptyList())
            .mapNotNull { item ->
                val r = item.toSearchResult()
                r.imageUrl.takeIf { it.isNotBlank() }?.let { BrowsePaths.normalize(r.path) to it }
            }.toMap()
    }

    // ---- search ------------------------------------------------------------

    /** Talks matching [query]; [languages] narrows them to those ISO codes (null = every language). */
    suspend fun searchTalks(query: String, languages: List<String>? = null): List<SearchResult> = withContext(Dispatchers.IO) {
        search.search(SearchKind.TALK, query, languages = languages?.takeIf { it.isNotEmpty() }, pageSize = 50).items.map { it.item.toSearchResult() }
    }

    suspend fun searchSeries(query: String): List<SearchResult> = withContext(Dispatchers.IO) {
        search.search(SearchKind.SERIES, query, pageSize = 50).items.map { it.item.toSearchResult() }
    }

    /** Transcripts and other texts containing [query] (signed-in Order members also get seminars). */
    suspend fun searchTexts(query: String): List<TranscriptHit> = withContext(Dispatchers.IO) {
        search.search(SearchKind.TEXT, query, pageSize = 50).items.map { hit ->
            TranscriptHit(
                id = hit.item.id,
                title = hit.item.title,
                // `subtitle` is the name to show; `speaker` is the speaker's slug.
                speaker = hit.item.subtitle ?: hit.item.speaker ?: "",
                imageUrl = hit.item.image ?: "",
                kindLabel = TranscriptText.kindLabelForId(hit.item.id),
                excerpt = TranscriptText.excerpt(hit.excerptHtml),
            )
        }
    }

    // ---- podcasts -----------------------------------------------------------

    suspend fun getPodcasts(): List<Podcast> = withContext(Dispatchers.IO) {
        podcasts.listPodcasts().items.map {
            Podcast(
                slug = it.slug, title = it.title, tagline = it.tagline, description = it.description ?: "", imageUrl = it.image ?: "",
                rssUrl = it.links.rss, appleUrl = it.links.apple ?: "", spotifyUrl = it.links.spotify ?: "", youtubeUrl = it.links.youtube ?: "",
            )
        }
    }

    /** A podcast's episodes, newest first, 24 to a page. */
    suspend fun getEpisodes(slug: String, page: Int): List<PodcastEpisode> = withContext(Dispatchers.IO) {
        podcasts.listPodcastEpisodes(slug, page = page, pageSize = 24).items.map { it.toDomain() }
    }

    suspend fun getEpisode(id: String): PodcastEpisode? = withContext(Dispatchers.IO) {
        try { podcasts.getPodcastEpisode(id).toDomain() } catch (e: ClientException) { if (e.statusCode == 404) null else throw e }
    }

    /** Episodes of either podcast matching [query]. Search doesn't give their audio: [getEpisode] does. */
    suspend fun searchPodcasts(query: String): List<PodcastEpisode> = withContext(Dispatchers.IO) {
        search.search(SearchKind.PODCAST, query, pageSize = 50).items.map { hit ->
            PodcastEpisode(
                id = hit.item.id,
                title = hit.item.title,
                // `subtitle` is the name to show; `speaker` is the speaker's slug.
                speaker = hit.item.subtitle ?: hit.item.speaker ?: "",
                publishedAt = hit.item.publishedAt?.toString() ?: "",
                durationSeconds = (hit.item.durationSeconds ?: 0).coerceAtLeast(0),
                imageUrl = hit.item.image ?: "",
                description = PodcastRules.cleanDescription(hit.item.descriptionText ?: ""),
            )
        }
    }

    private fun com.dharmachakra.fba_android.api.models.PodcastEpisode.toDomain() = PodcastEpisode(
        id = id, podcast = podcast, title = title, speaker = speaker ?: "", publishedAt = publishedAt.toString(),
        durationSeconds = (durationSeconds ?: 0).coerceAtLeast(0), audioUrl = mp3, imageUrl = image ?: "",
        description = PodcastRules.cleanDescription(descriptionText),
    )

    // ---- related talks -----------------------------------------------------

    suspend fun getRelatedTalks(catNum: String): List<SearchResult> = withContext(Dispatchers.IO) {
        catalogue.listRelatedTalks(catNum, pageSize = 24).items.map { it.toSearchResult() }
    }

    // ---- home ---------------------------------------------------------------

    /** Featured posts for the Home carousel. */
    suspend fun getFeatured(): List<com.dharmachakra.fba_android.domain.model.Featured> = withContext(Dispatchers.IO) {
        service.getHome().highlightedContent.map {
            com.dharmachakra.fba_android.domain.model.Featured(
                title = it.title,
                imageUrl = it.image ?: "",
                webUrl = it.webUrl,
                description = it.description ?: it.subtitle ?: "",
                bandColor = it.bandColor ?: "",
            )
        }
    }

    /** Home sections by kind ("speakers", "places", "popular", ...), for Explore rows. */
    suspend fun getHomeSections(): Map<String, List<SearchResult>> = withContext(Dispatchers.IO) {
        service.getHome().sections.associate { it.kind.value to it.items.map { item -> item.toSearchResult() } }
    }

    data class LanguageEntry(val code: String, val name: String, val nativeName: String)

    /** The site's talk languages (from /meta), for Explore and the Talk languages setting. */
    suspend fun getLanguages(): List<LanguageEntry> = withContext(Dispatchers.IO) {
        service.getMeta().languages.map { LanguageEntry(it.code, it.name, it.nativeName ?: it.name) }
    }

    // ---- digital legacy ----------------------------------------------------

    suspend fun getDigitalLegacy(): DigitalLegacy = withContext(Dispatchers.IO) {
        val p = service.getDigitalLegacyPage()
        DigitalLegacy(
            title = p.title,
            description = p.bodyText,
            sampleCatNum = p.sample.catNum,
            seriesPath = "/series/details?num=${p.seriesCatNum}",
        )
    }

    // ---- mappers: v2 -> domain ---------------------------------------------

    private fun ListItem.toSearchResult(): SearchResult {
        val path = when (kind) {
            ListItemKind.TALK -> "/audio/details?num=$id"
            ListItemKind.SERIES -> "/series/details?num=$id"
            ListItemKind.SPEAKER -> "/browse?s=$id"
            ListItemKind.PLACE -> "/browse?p=$id"
            ListItemKind.THEME -> "/browse?th=$id"
            ListItemKind.GENRE -> "/browse?genre=$id"
            ListItemKind.YEAR -> "/browse?y=$id"
            ListItemKind.COLLECTION -> "/collection/$id"
            // Podcast episodes and texts aren't routed in this build: open them on the site.
            ListItemKind.PODCAST_EPISODE, ListItemKind.TEXT, ListItemKind.UNKNOWN -> webUrl
        }
        return SearchResult(
            catNum = id,
            title = title,
            speaker = subtitle ?: "",
            imageUrl = image ?: "",
            path = path,
            year = year ?: 0,
            centre = placeName ?: "",
            omOnly = omOnly,
            durationSeconds = (durationSeconds ?: 0).coerceAtLeast(0),
            talkCount = (talkCount ?: 0).coerceAtLeast(0),
            speakerSlug = speaker ?: "",
        )
    }

    private fun ListItemPage.toListPage(titleOverride: String? = null) = ListPage(
        items = items.map { it.toSearchResult() },
        totalItems = paging.total,
        page = paging.page,
        title = titleOverride?.takeIf { it.isNotBlank() } ?: title ?: "",
    )

    private fun CollectionPage.toListPage() = ListPage(
        items = items.map { it.toSearchResult() },
        totalItems = paging.total,
        page = paging.page,
        title = title,
        description = descriptionText ?: "",
        imageUrl = image ?: "",
        children = children.map { it.toSearchResult() },
        parentSlug = parent?.slug ?: "",
        parentTitle = parent?.title ?: "",
    )

    private fun Series.toListPage() = ListPage(
        items = members.map { it.toSearchResult() },
        totalItems = members.size,
        page = 1,
        title = title,
        description = blurbText,
        imageUrl = image ?: "",
        hasRemaster = hasRemaster,
        omOnly = omOnly,
        speaker = speaker?.name ?: speakers.firstOrNull()?.name ?: "",
        speakers = speakers.map { it.name },
        speakerSlug = speaker?.slug ?: speakers.firstOrNull()?.slug ?: "",
        year = year ?: 0,
        bannerUrl = marqueeImage ?: "",
        catNum = catNum,
    )

    private fun extractNum(path: String): String =
        Regex("num=([^&]+)").find(path)?.groupValues?.get(1)
            ?.let { runCatching { URLDecoder.decode(it, "UTF-8") }.getOrDefault(it) } ?: path

    private fun listKindFor(type: String): ListKind? = when (type.lowercase().replace("_", "")) {
        "latest" -> ListKind.LATEST
        "popular" -> ListKind.POPULAR
        "titles" -> ListKind.TITLES
        "introductions" -> ListKind.INTRODUCTIONS
        "meditation" -> ListKind.MEDITATION
        "serieslatest" -> ListKind.SERIES_LATEST
        "seriessangharakshita" -> ListKind.SERIES_SANGHARAKSHITA
        "seriesotherspeakers" -> ListKind.SERIES_OTHER_SPEAKERS
        "allseries" -> ListKind.ALL_SERIES
        "ordertalks", "order" -> ListKind.ORDER_TALKS
        "remastered" -> ListKind.REMASTERED
        else -> null
    }

    companion object {
        private const val PAGE = ListPage.PAGE_SIZE
        private const val INDEX_PAGE = 1000   // indexes allow up to 1000; fetch whole

        /**
         * The domain MenuNode `link` for a v2 menu kind/target, in the website's URL
         * shapes so MenuNode.toSource()/collectionSlug/talkCatNum keep routing it.
         * `index` targets (speakers/places/years/themes) become `/browse?cat=…`,
         * which [apiCollection] serves from the full index endpoints.
         */
        fun menuLink(kind: MenuNodeKind, target: String?, webUrl: String?): String {
            val t = target ?: ""
            return when (kind) {
                MenuNodeKind.LIST -> "/browse?cat=$t"
                MenuNodeKind.COLLECTION -> "/collection/$t"
                MenuNodeKind.TALK -> "/audio/details?num=$t"
                MenuNodeKind.SERIES -> "/series/details?num=$t"
                MenuNodeKind.SPEAKER -> "/browse?s=$t"
                MenuNodeKind.PLACE -> "/browse?p=$t"
                MenuNodeKind.THEME -> "/browse?th=$t"
                MenuNodeKind.YEAR -> "/browse?y=$t"
                MenuNodeKind.LANGUAGE -> "/browse?lang=$t"
                MenuNodeKind.INDEX -> "/browse?cat=$t"
                MenuNodeKind.GROUP -> "#"
                MenuNodeKind.PAGE, MenuNodeKind.EXTERNAL, MenuNodeKind.UNKNOWN -> webUrl ?: "#"
            }
        }
    }
}
