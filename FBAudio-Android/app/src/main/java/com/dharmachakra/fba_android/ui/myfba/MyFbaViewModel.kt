package com.dharmachakra.fba_android.ui.myfba

import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.map
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.dharmachakra.fba_android.data.auth.AuthRepository
import com.dharmachakra.fba_android.data.auth.AuthState
import com.dharmachakra.fba_android.data.local.AppSettings
import com.dharmachakra.fba_android.data.local.DownloadDao
import com.dharmachakra.fba_android.data.local.DownloadStatus
import com.dharmachakra.fba_android.data.local.RecentlyListenedDao
import com.dharmachakra.fba_android.data.local.RecentlyListenedEntity
import com.dharmachakra.fba_android.data.repository.ContentRepository
import com.dharmachakra.fba_android.data.repository.HistoryRepository
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import javax.inject.Inject

data class MyFbaUiState(
    val recentlyListened: List<RecentlyListenedEntity> = emptyList(),
    val downloadedCatNums: Set<String> = emptySet(),
    /** Completed audio downloads: count and bytes on the phone. */
    val downloadCount: Int = 0,
    val downloadBytes: Long = 0,
) {
    /** Unfinished talks played in the last 90 days, most recent first (Continue listening). */
    val continueListening: List<RecentlyListenedEntity>
        get() = MyFbaRules.continueListening(recentlyListened, System.currentTimeMillis())
    val isNewListener: Boolean get() = recentlyListened.isEmpty()
}

@HiltViewModel
class MyFbaViewModel @Inject constructor(
    downloadDao: DownloadDao,
    private val settings: AppSettings,
    private val auth: AuthRepository,
    private val history: HistoryRepository,
    private val content: ContentRepository,
    private val recentlyListenedDao: RecentlyListenedDao,
    private val downloads: com.dharmachakra.fba_android.data.repository.DownloadRepository,
    private val resolver: com.dharmachakra.fba_android.player.PlaybackResolver,
    private val usage: com.dharmachakra.fba_android.data.usage.UsageTracker,
) : ViewModel() {

    /** Podcasts followed in this app, each with its latest episodes (My FBA shows the newest). */
    val followedPodcasts: StateFlow<List<com.dharmachakra.fba_android.ui.explore.PodcastRow>> =
        settings.followedPodcasts.map { followed ->
            if (followed.isEmpty()) emptyList()
            else content.getPodcasts().filter { it.slug in followed }.map { p ->
                com.dharmachakra.fba_android.ui.explore.PodcastRow(p, runCatching { content.getEpisodes(p.slug) }.getOrDefault(emptyList()).take(1))
            }
        }.stateIn(viewModelScope, kotlinx.coroutines.flow.SharingStarted.WhileSubscribed(5_000), emptyList())

    /** Mark a talk finished (Continue listening swipe): it leaves the list. */
    fun markFinished(catNum: String) {
        viewModelScope.launch {
            recentlyListenedDao.markFinished(catNum)
            resolver.prefs.edit().remove("last_position_$catNum").remove("last_track_index_$catNum").apply()
            usage.onFinished(catNum)       // listening to it again is a new play
            history.markFinished(catNum)   // and on the account, when signed in
        }
    }

    /** Clear listening history on the phone (resume points too), and optionally on the account. */
    fun clearHistory(alsoAccount: Boolean) {
        viewModelScope.launch {
            // The account forgets the whole history and every saved position, for good.
            if (alsoAccount) history.clearAccountHistory()
            recentlyListenedDao.deleteAll()
            val prefs = resolver.prefs
            prefs.edit().apply {
                remove("last_cat_num")   // the talk waiting in the Now Playing bar
                prefs.all.keys.filter { it.startsWith("last_position_") || it.startsWith("last_track_index_") || it.startsWith("last_duration_") }
                    .forEach { remove(it) }
            }.apply()
        }
    }

    fun removeAllDownloads() {
        viewModelScope.launch { downloads.deleteAllDownloads() }
    }

    private val _uiState = MutableStateFlow(MyFbaUiState())
    val uiState: StateFlow<MyFbaUiState> = _uiState
    val authState: StateFlow<AuthState> = auth.state
    val englishOnly: StateFlow<Boolean> = settings.englishOnly
    val preferRemastered: StateFlow<Boolean> = settings.preferRemastered
    val wifiOnlyDownloads: StateFlow<Boolean> = settings.wifiOnlyDownloads
    val autoplayNext: StateFlow<Boolean> = settings.autoplayNext

    fun setAutoplayNext(value: Boolean) = settings.setAutoplayNext(value)

    init {
        viewModelScope.launch {
            combine(
                recentlyListenedDao.getRecentlyListened(),
                downloadDao.getCompletedDownloads(),
            ) { recent, downloads ->
                recent to downloads.filter { it.status == DownloadStatus.COMPLETE && it.filePath.isNotBlank() }
            }.collect { (recent, done) ->
                _uiState.value = MyFbaUiState(
                    recentlyListened = recent,
                    downloadedCatNums = done.map { it.catNum }.toSet(),
                    downloadCount = done.size,
                    downloadBytes = done.sumOf { it.totalBytes.coerceAtLeast(it.downloadedBytes) },
                )
            }
        }
    }

    fun syncHistory() {
        viewModelScope.launch { history.syncFromServer() }
    }

    fun logout() {
        viewModelScope.launch { auth.logout() }
    }

    val talkLanguages: StateFlow<Set<String>> = settings.talkLanguages

    private val _languages = MutableStateFlow<List<com.dharmachakra.fba_android.data.remote.api.V2Catalogue.LanguageEntry>>(emptyList())
    /** The site's talk languages, in the design's order (for the Talk languages screen). */
    val languages: StateFlow<List<com.dharmachakra.fba_android.data.remote.api.V2Catalogue.LanguageEntry>> = _languages

    fun loadLanguages() {
        if (_languages.value.isNotEmpty()) return
        viewModelScope.launch {
            val all = content.getLanguages()
            val order = com.dharmachakra.fba_android.domain.TalkLanguages.sort(all.map { it.code })
            _languages.value = all.sortedBy { order.indexOf(it.code) }
        }
    }

    fun toggleTalkLanguage(code: String) {
        settings.setTalkLanguages(com.dharmachakra.fba_android.domain.TalkLanguages.toggle(settings.talkLanguages.value, code))
        content.invalidateMemo()
    }

    fun setPreferRemastered(value: Boolean) = settings.setPreferRemastered(value)

    fun setWifiOnlyDownloads(value: Boolean) = settings.setWifiOnlyDownloads(value)
}
