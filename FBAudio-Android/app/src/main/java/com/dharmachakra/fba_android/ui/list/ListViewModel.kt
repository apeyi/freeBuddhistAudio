package com.dharmachakra.fba_android.ui.list

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.dharmachakra.fba_android.data.repository.ContentRepository
import com.dharmachakra.fba_android.domain.model.ContentSource
import com.dharmachakra.fba_android.domain.model.ListPage
import com.dharmachakra.fba_android.domain.model.ListSort
import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.ui.friendlyError
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject
import com.dharmachakra.fba_android.data.local.DownloadStatus
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update

data class ListUiState(
    val title: String = "",
    val description: String = "",
    val imageUrl: String = "",
    val isSeries: Boolean = false,
    val hasRemaster: Boolean = false,
    val items: List<SearchResult> = emptyList(),
    val totalItems: Int = 0,
    val isLoading: Boolean = true,
    val isLoadingMore: Boolean = false,
    val hasMore: Boolean = false,
    val error: String? = null,
    /** Series pages. */
    val speaker: String = "",
    val year: Int = 0,
    val bannerUrl: String = "",
    val catNum: String = "",
    val source: ContentSource? = null,
    /** Series: how many of its talks are on this phone, and whether more are on their way. */
    val downloadedCount: Int = 0,
    val isDownloading: Boolean = false,
    /** Saved progress per talk (Recently listened), for listened ticks and Resume Talk n. */
    val saved: Map<String, SeriesProgress.Saved> = emptyMap(),
    /** Small grey label above the title: PLACE, YEAR, SPEAKER, COLLECTION, SERIES. */
    val label: String = "",
    /** Sort chips (empty when the list cannot be sorted) and the one selected. */
    val sortOptions: List<ListSort> = emptyList(),
    val sort: ListSort? = null,
    /** Series pages: every speaker, the first speaker's slug, and that speaker's other series. */
    val speakers: List<String> = emptyList(),
    val speakerSlug: String = "",
    val moreSeries: List<SearchResult> = emptyList(),
    /** Collection pages: sub-collections and the parent collection. */
    val children: List<SearchResult> = emptyList(),
    val parentSlug: String = "",
    val parentTitle: String = "",
    /** Collection pages: the collection's slug (its place in the rainbow). */
    val slug: String = "",
    /** A sub-collection's position among its parent's tiles (-1 when not known), so its header matches its tile. */
    val indexInParent: Int = -1,
) {
    /** Length of the whole series, from its talks; 0 when any length is unknown. */
    val seriesSeconds: Int
        get() = if (items.isNotEmpty() && items.all { it.durationSeconds > 0 }) items.sumOf { it.durationSeconds } else 0

    val seriesResume: SeriesProgress.Resume?
        get() = if (isSeries) SeriesProgress.resume(items.map { it.catNum }, saved) else null
}

/** A paginated list of talks/series from any [ContentSource]. */
@HiltViewModel
class ListViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val content: ContentRepository,
    private val recentlyListened: com.dharmachakra.fba_android.data.local.RecentlyListenedDao,
    private val talkRepository: com.dharmachakra.fba_android.data.repository.TalkRepository,
    private val downloadRepository: com.dharmachakra.fba_android.data.repository.DownloadRepository,
    private val settings: com.dharmachakra.fba_android.data.local.AppSettings,
) : ViewModel() {

    /** Series: keeps the download button's "2 of 7" and "Downloaded" up to date. */
    private fun watchDownloads() {
        if (source !is ContentSource.Series) return
        viewModelScope.launch {
            combine(downloadRepository.observeAllDownloads(), _uiState.map { s -> s.items.map { it.catNum } }.distinctUntilChanged(), requested) { rows, ids, asked ->
                val mine = rows.filter { it.catNum in ids && !it.isTranscriptOnly }
                val done = mine.count { it.status == DownloadStatus.COMPLETE }
                done to (asked || mine.any { it.status == DownloadStatus.PENDING || it.status == DownloadStatus.DOWNLOADING })
            }.collect { (done, busy) -> _uiState.update { it.copy(downloadedCount = done, isDownloading = busy) } }
        }
    }

    /** True while [downloadAll] is still looking up the talks it will queue. */
    private val requested = MutableStateFlow(false)

    /** Series: download every talk (fetches each talk's tracks, then queues its download). */
    fun downloadAll() {
        if (requested.value) return
        val items = _uiState.value.items.filter { !it.isSeries && !it.isBrowseLink && !it.isCollection }
        requested.value = true
        viewModelScope.launch {
          try {
            for (item in items) {
                // A transcript on its own is not the talk, and a failed download gets another try.
                val existing = downloadRepository.getDownload(item.catNum)
                if (existing != null && !existing.isTranscriptOnly && existing.status != DownloadStatus.FAILED) continue
                val talk = talkRepository.getTalkDetail(item.catNum) ?: continue
                val useRemaster = talk.hasRemaster && settings.useRemaster(talk.catNum)
                downloadRepository.startDownload(
                    catNum = talk.catNum, title = talk.title, speaker = talk.speaker, imageUrl = talk.imageUrl,
                    audioUrl = talk.audioUrl,
                    trackUrls = talk.tracks.map { if (useRemaster && it.hasRemaster) it.remasterAudioUrl else it.audioUrl },
                    transcriptUrl = talk.transcriptUrl,
                    audioVersion = if (useRemaster) "remastered" else "original",
                )
            }
          } finally {
            requested.value = false
          }
        }
    }
    private val source: ContentSource? = savedStateHandle.get<String>("source")?.let { ContentSource.decode(it) }
    private val initialTitle: String = savedStateHandle.get<String>("title") ?: ""

    private val _uiState = MutableStateFlow(
        ListUiState(
            title = initialTitle, isSeries = source is ContentSource.Series, label = labelFor(source),
            sortOptions = ListRules.sortOptions(source), sort = ListRules.defaultSort(source),
            slug = (source as? ContentSource.NamedCollection)?.slug ?: "",
            source = source,
        )
    )
    val uiState: StateFlow<ListUiState> = _uiState

    private var lastPage: ListPage? = null

    init {
        load()
        watchDownloads()
        viewModelScope.launch {
            recentlyListened.getRecentlyListened().collect { rows ->
                _uiState.value = _uiState.value.copy(
                    saved = rows.associate { it.catNum to SeriesProgress.Saved(it.positionMs, it.totalDurationSeconds, it.listenedAt) },
                )
            }
        }
    }

    fun load() {
        val src = source ?: run {
            _uiState.value = _uiState.value.copy(isLoading = false, error = "Nothing to show")
            return
        }
        viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isLoading = true, error = null)
            try {
                val page = content.getPage(src, 1, sort = _uiState.value.sort)
                lastPage = page
                // A sub-collection's header takes the colours of its tile on the parent's page.
                val parentSlug = page.parentSlug.orEmpty()
                val indexInParent = if (parentSlug.isBlank() || src !is ContentSource.NamedCollection) -1 else try {
                    content.getPage(ContentSource.NamedCollection(parentSlug), 1).children.orEmpty().indexOfFirst { it.catNum == src.slug }
                } catch (_: Exception) { -1 }
                _uiState.value = _uiState.value.copy(
                    indexInParent = indexInParent,
                    title = page.title.ifBlank { initialTitle },
                    description = page.description,
                    imageUrl = page.imageUrl,
                    hasRemaster = page.hasRemaster,
                    items = page.items,
                    totalItems = page.totalItems,
                    hasMore = page.hasMore,
                    isLoading = false,
                    // orEmpty(): pages cached (Gson) before these fields existed read back null.
                    speaker = page.speaker.orEmpty(),
                    year = page.year,
                    bannerUrl = page.bannerUrl.orEmpty(),
                    catNum = page.catNum.orEmpty(),
                    speakers = page.speakers.orEmpty(),
                    speakerSlug = page.speakerSlug.orEmpty(),
                    children = page.children.orEmpty(),
                    parentSlug = page.parentSlug.orEmpty(),
                    parentTitle = page.parentTitle.orEmpty(),
                )
                if (src is ContentSource.Series) loadMoreSeries(page.speakerSlug.orEmpty(), page.catNum.orEmpty())
            } catch (e: Exception) {
                _uiState.value = _uiState.value.copy(isLoading = false, error = friendlyError(e))
            }
        }
    }

    /** The speaker's other series, for the "More series" tab. */
    private fun loadMoreSeries(speakerSlug: String, catNum: String) {
        if (speakerSlug.isBlank() || _uiState.value.moreSeries.isNotEmpty()) return
        viewModelScope.launch {
            val series = content.getSpeakerSeries(speakerSlug).filter { it.catNum != catNum }
            _uiState.value = _uiState.value.copy(moreSeries = series)
        }
    }

    /** Pick a sort chip: reloads the list from the first page in that order. */
    fun setSort(sort: ListSort) {
        if (sort == _uiState.value.sort || sort !in _uiState.value.sortOptions) return
        _uiState.value = _uiState.value.copy(sort = sort)
        load()
    }

    fun loadMore() {
        val src = source ?: return
        val prev = lastPage ?: return
        if (_uiState.value.isLoadingMore || !_uiState.value.hasMore) return
        viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isLoadingMore = true)
            try {
                val page = content.getPage(src, prev.page + 1, prev, sort = _uiState.value.sort)
                lastPage = page.copy(apiUrl = page.apiUrl.ifBlank { prev.apiUrl }, apiQuery = page.apiQuery.ifBlank { prev.apiQuery })
                val seen = _uiState.value.items.mapTo(HashSet()) { "${it.path}|${it.catNum}" }
                val fresh = page.items.filter { seen.add("${it.path}|${it.catNum}") }
                _uiState.value = _uiState.value.copy(
                    items = _uiState.value.items + fresh,
                    hasMore = page.hasMore && page.items.isNotEmpty(),
                    isLoadingMore = false,
                )
            } catch (_: Exception) {
                // Keep what we have; the user can scroll again to retry.
                _uiState.value = _uiState.value.copy(isLoadingMore = false)
            }
        }
    }
}

/** The grey label above a list's title, from where the list comes from. */
fun labelFor(source: ContentSource?): String = when (source) {
    is ContentSource.Series -> "SERIES"
    is ContentSource.NamedCollection -> "COLLECTION"
    is ContentSource.Browse -> when {
        Regex("[?&]p=").containsMatchIn(source.path) -> "PLACE"
        Regex("[?&]y=").containsMatchIn(source.path) -> "YEAR"
        Regex("[?&]s=").containsMatchIn(source.path) -> "SPEAKER"
        Regex("[?&](th|genre)=").containsMatchIn(source.path) -> "THEME"
        Regex("[?&]lang=").containsMatchIn(source.path) -> "LANGUAGE"
        else -> ""
    }
    else -> ""
}
