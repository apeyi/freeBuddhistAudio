package com.dharmachakra.fba_android.ui.podcast

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.dharmachakra.fba_android.data.local.AppSettings
import com.dharmachakra.fba_android.data.repository.ContentRepository
import com.dharmachakra.fba_android.domain.model.Podcast
import com.dharmachakra.fba_android.domain.model.PodcastEpisode
import com.dharmachakra.fba_android.ui.friendlyError
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

data class PodcastUiState(
    val podcast: Podcast? = null,
    val episodes: List<PodcastEpisode> = emptyList(),
    val isLoading: Boolean = true,
    val isLoadingMore: Boolean = false,
    /** False once a page comes back short: there are no older episodes to ask for. */
    val canLoadMore: Boolean = true,
    val error: String? = null,
    val followed: Boolean = false,
    val showFollowSheet: Boolean = false,
)

/** A podcast's page: what it is, where to follow it, and its episodes, newest first. */
@HiltViewModel
class PodcastViewModel @Inject constructor(
    private val content: ContentRepository,
    private val settings: AppSettings,
    savedStateHandle: SavedStateHandle,
) : ViewModel() {
    private val slug: String = savedStateHandle["slug"] ?: ""

    private val _uiState = MutableStateFlow(PodcastUiState())
    val uiState: StateFlow<PodcastUiState> = _uiState

    private var page = 1

    init {
        viewModelScope.launch {
            settings.followedPodcasts.collect { f -> _uiState.value = _uiState.value.copy(followed = slug in f) }
        }
        load()
    }

    fun retry() = load()

    private fun load() {
        _uiState.value = _uiState.value.copy(isLoading = true, error = null)
        viewModelScope.launch {
            try {
                val podcast = content.getPodcasts().firstOrNull { it.slug == slug }
                val episodes = content.getEpisodes(slug)
                page = 1
                _uiState.value = _uiState.value.copy(
                    podcast = podcast, episodes = episodes, isLoading = false, canLoadMore = episodes.size >= PAGE_SIZE,
                    error = if (podcast == null) "This podcast could not be loaded." else null,
                )
            } catch (e: Exception) {
                _uiState.value = _uiState.value.copy(isLoading = false, error = friendlyError(e))
            }
        }
    }

    fun loadMore() {
        val s = _uiState.value
        if (s.isLoading || s.isLoadingMore || !s.canLoadMore) return
        _uiState.value = s.copy(isLoadingMore = true)
        viewModelScope.launch {
            try {
                val more = content.getEpisodes(slug, page + 1)
                page++
                val known = _uiState.value.episodes.map { it.id }.toSet()
                _uiState.value = _uiState.value.copy(
                    episodes = _uiState.value.episodes + more.filter { it.id !in known },
                    isLoadingMore = false, canLoadMore = more.size >= PAGE_SIZE,
                )
            } catch (_: Exception) {
                // Leave what is showing; scrolling to the end again retries.
                _uiState.value = _uiState.value.copy(isLoadingMore = false)
            }
        }
    }

    fun showFollowSheet(show: Boolean) { _uiState.value = _uiState.value.copy(showFollowSheet = show) }

    fun setFollowed(followed: Boolean) = settings.setPodcastFollowed(slug, followed)

    private companion object { const val PAGE_SIZE = 24 }
}
