package com.dharmachakra.fba_android.ui.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.dharmachakra.fba_android.data.auth.AuthRepository
import com.dharmachakra.fba_android.data.auth.AuthState
import com.dharmachakra.fba_android.data.repository.ContentRepository
import com.dharmachakra.fba_android.domain.model.DigitalLegacy
import com.dharmachakra.fba_android.domain.model.SangharakshitaData
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class HomeUiState(
    val sangharakshitaTalkCount: Int = SangharakshitaData.allTalksAsSearchResults().size,
    val sangharakshitaSeriesCount: Int = SangharakshitaData.series.size,
    val digitalLegacy: DigitalLegacy? = null,
    /** Featured posts, in random order like the website's carousel. */
    val featured: List<com.dharmachakra.fba_android.domain.model.Featured> = emptyList(),
)

@HiltViewModel
class HomeViewModel @Inject constructor(
    private val content: ContentRepository,
    auth: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(HomeUiState())
    val uiState: StateFlow<HomeUiState> = _uiState
    val authState: StateFlow<AuthState> = auth.state

    private var loadingLegacy = false
    private var loadingFeatured = false

    init { loadMissing() }

    /** Fetch what isn't there yet: at the start, on coming back, and when the phone is online again. */
    fun loadMissing() {
        // Fetch first, then update: reading the state before the fetch would overwrite
        // whatever the other loader set in the meantime.
        if (_uiState.value.digitalLegacy == null && !loadingLegacy) viewModelScope.launch {
            loadingLegacy = true
            // Warm the menu cache so Collections/Themes/People/Places open instantly.
            try { content.getMenu() } catch (_: Exception) { }
            val legacy = content.getDigitalLegacy()
            _uiState.update { it.copy(digitalLegacy = legacy) }
            loadingLegacy = false
        }
        if (_uiState.value.featured.isEmpty() && !loadingFeatured) viewModelScope.launch {
            loadingFeatured = true
            val featured = content.getFeatured().shuffled()
            _uiState.update { it.copy(featured = featured) }
            loadingFeatured = false
        }
    }
}
