package com.dharmachakra.fba_android.data.repository

import com.dharmachakra.fba_android.domain.model.Track
import com.dharmachakra.fba_android.domain.PodcastRules
import com.dharmachakra.fba_android.data.local.TalkDao
import com.dharmachakra.fba_android.data.local.TalkEntity
import com.dharmachakra.fba_android.data.remote.BrowsePage
import com.dharmachakra.fba_android.data.remote.BrowsePaths
import com.dharmachakra.fba_android.data.remote.TrackDurations
import com.dharmachakra.fba_android.data.remote.api.V2TalkMapper
import com.dharmachakra.fba_android.domain.model.BrowseCategory
import com.dharmachakra.fba_android.domain.model.CategoryType
import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.ListPage
import com.dharmachakra.fba_android.domain.model.SangharakshitaData
import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.domain.model.Talk
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import javax.inject.Inject

class TalkRepository @Inject constructor(
    private val v2: com.dharmachakra.fba_android.data.remote.api.V2Catalogue,
    private val trackDurations: TrackDurations,
    private val talkDao: TalkDao,
) {
    // In-memory cache for browse results (keyed by browseUrl), capped size
    private val browseCache = LinkedHashMap<String, List<SearchResult>>(16, 0.75f, true)

    init {
        // Prune talks cached more than 30 days ago on startup, except downloaded ones
        kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.Dispatchers.IO).launch {
            val thirtyDaysAgo = System.currentTimeMillis() - 30L * 24 * 60 * 60 * 1000
            talkDao.deleteOlderThan(thirtyDaysAgo)
        }
    }
    fun observeCachedTalks(): Flow<List<Talk>> {
        return talkDao.getAllTalks().map { entities -> entities.map { it.toDomain() } }
    }

    fun observeTalk(catNum: String): Flow<Talk?> {
        return talkDao.observeTalk(catNum).map { it?.toDomain() }
    }

    /**
     * Null-swallowing convenience for best-effort callers (player restore, etc.)
     * where a missing talk and a network failure are handled the same way.
     * UI that can offer a Retry should use [fetchTalkDetail] instead.
     */
    suspend fun getTalkDetail(catNum: String): Talk? {
        return try {
            fetchTalkDetail(catNum)
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Like [getTalkDetail] but propagates network errors to the caller.
     * [forceRefresh] bypasses the cache — used when signed in, so the talk carries
     * the account's saved position and Order-only visibility. When the network
     * fails, a cached copy (however old) is returned so downloads still open offline.
     */
    suspend fun fetchTalkDetail(catNum: String, forceRefresh: Boolean = false): Talk? {
        if (PodcastRules.isEpisode(catNum)) return fetchEpisode(catNum)
        val cached = talkDao.getTalk(catNum)
        // Entries cached before the app read talks from /api/v2 are refetched once.
        if (!forceRefresh && cached != null && cached.cachedAt >= TALK_CACHE_EPOCH) return cached.toDomain()

        val talk = try {
            v2.getTalk(catNum)?.let { trackDurations.fillMissing(it) }
        } catch (e: com.dharmachakra.fba_android.data.remote.api.OrderOnlyException) {
            throw e
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            return cached?.toDomain() ?: throw e
        } ?: return null
        talkDao.insertTalk(TalkEntity.fromDomain(talk))
        return talk
    }

    companion object {
        /** 2026-11-27: talks now come from /api/v2 (track ids, transcript marker) — older cache rows are stale. */
        const val TALK_CACHE_EPOCH = 1_795_800_000_000L
        private const val PAGED = "v2"

        /** The Browse screen's fixed starting points. */
        fun browseCategories(currentYear: Int): List<BrowseCategory> = buildList {
            add(BrowseCategory("Sangharakshita", "Sangharakshita", CategoryType.SANGHARAKSHITA, "sang://root"))
            for (year in currentYear downTo 2010) {
                add(BrowseCategory("year_$year", year.toString(), CategoryType.YEAR, "${BrowsePaths.SITE}/browse?y=$year"))
            }
        }
    }

    /** General audio search via FBA API. */
    suspend fun searchAudio(query: String, languages: List<String>? = null): List<SearchResult> {
        return v2.searchTalks(query, languages)
    }

    /** Talks related to [catNum], for the talk page's Related talks tab and Up next. */
    suspend fun getRelatedTalks(catNum: String): List<SearchResult> =
        if (PodcastRules.isEpisode(catNum)) emptyList() else v2.getRelatedTalks(catNum)

    /**
     * A podcast episode as something the player can play: one track, the episode's own artwork.
     * Kept like a talk, so an episode in Recently listened still opens without a connection.
     */
    private suspend fun fetchEpisode(catNum: String): Talk? {
        val cached = talkDao.getTalk(catNum)
        if (cached != null) return cached.toDomain()
        val e = v2.getEpisode(PodcastRules.episodeId(catNum)) ?: return null
        val talk = Talk(
            catNum = catNum,
            title = e.title,
            speaker = e.speaker,
            year = e.publishedAt.take(4).toIntOrNull() ?: 0,
            genre = "",
            durationSeconds = e.durationSeconds,
            imageUrl = e.imageUrl,
            audioUrl = e.audioUrl,
            description = e.description,
            tracks = listOf(Track(title = e.title, durationSeconds = e.durationSeconds, audioUrl = e.audioUrl)),
        )
        talkDao.insertTalk(TalkEntity.fromDomain(talk))
        return talk
    }

    suspend fun searchPodcasts(query: String) = v2.searchPodcasts(query)

    /** Series search via FBA API. */
    suspend fun searchSeries(query: String): List<SearchResult> {
        return v2.searchSeries(query)
    }

    fun getBrowseCategories(): List<BrowseCategory> =
        browseCategories(java.util.Calendar.getInstance().get(java.util.Calendar.YEAR))

    /** First page of a speaker / place / year listing or a whole series, addressed by its website URL. */
    suspend fun getTalksByBrowseUrl(browseUrl: String): BrowsePage {
        val path = browseUrl.trim().removePrefix(BrowsePaths.SITE)
        if (path.startsWith("/series/")) {
            val page = v2.getPage(ContentSource.Series(path), 1)
            return BrowsePage(page.items, page.items.size, "", path, page.title)
        }
        // A series named by its title rather than its link: find it, then open it.
        Regex("[?&]ser=([^&]*)").find(path)?.groupValues?.get(1)?.let { raw ->
            val title = runCatching { java.net.URLDecoder.decode(raw, "UTF-8") }.getOrDefault(raw)
            val hit = v2.searchSeries(title).firstOrNull() ?: return BrowsePage(emptyList(), 0, "", path, title)
            val page = v2.getPage(ContentSource.Series(hit.path), 1)
            return BrowsePage(page.items, page.items.size, "", path, page.title.ifBlank { title })
        }
        val page = v2.getPage(ContentSource.Browse(path), 1)
        return BrowsePage(page.items, page.totalItems, PAGED, path, page.title)
    }

    /** Later pages of the list [getTalksByBrowseUrl] started; [startIndex] is 1-based. */
    suspend fun fetchMoreItems(apiBaseUrl: String, browseQueryString: String, startIndex: Int, count: Int): List<SearchResult> {
        if (apiBaseUrl != PAGED) return emptyList()
        val page = (startIndex - 1) / ListPage.PAGE_SIZE + 1
        return v2.getPage(ContentSource.Browse(browseQueryString), page).items
    }

    // Access-ordered LinkedHashMap mutates internal links even on get() — this is a
    // singleton hit from multiple coroutines, so every access must be synchronized.
    fun getCachedBrowse(key: String): List<SearchResult>? = synchronized(browseCache) {
        browseCache[key]
    }

    fun setCachedBrowse(key: String, items: List<SearchResult>) = synchronized(browseCache) {
        if (browseCache.size >= 50) {
            val oldest = browseCache.keys.first()
            browseCache.remove(oldest)
        }
        browseCache[key] = items
    }

    /** Transcript text for a talk. [transcriptUrl] is only a fallback source for the catNum. */
    suspend fun fetchTranscript(transcriptUrl: String, catNum: String? = null): String {
        val cat = catNum?.takeIf { it.isNotBlank() } ?: V2TalkMapper.catNumFromTranscriptUrl(transcriptUrl)
            ?: throw IllegalArgumentException("Transcript not available")
        return v2.getTranscriptText(cat)
    }

    /** A transcript for the reader (see [com.dharmachakra.fba_android.data.remote.api.V2Catalogue.getTranscriptDoc]). */
    suspend fun getTranscriptDoc(textId: String, catNum: String, query: String?) = v2.getTranscriptDoc(textId, catNum, query)

    suspend fun searchTexts(query: String) = v2.searchTexts(query)
}
