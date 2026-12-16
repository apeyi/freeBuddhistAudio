package com.dharmachakra.fba_android.ui.transcript

import android.content.Context
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.dharmachakra.fba_android.data.local.AppSettings
import com.dharmachakra.fba_android.data.remote.api.OrderOnlyException
import com.dharmachakra.fba_android.data.remote.api.V2TalkMapper
import com.dharmachakra.fba_android.data.repository.TalkRepository
import com.dharmachakra.fba_android.domain.TranscriptText
import com.dharmachakra.fba_android.domain.model.TranscriptDoc
import com.dharmachakra.fba_android.download.DownloadWorker
import com.dharmachakra.fba_android.player.ReadAloud
import com.dharmachakra.fba_android.ui.friendlyError
import com.dharmachakra.fba_android.ui.navigation.Routes
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import javax.inject.Inject

data class TranscriptUiState(
    val doc: TranscriptDoc? = null,
    val isLoading: Boolean = true,
    val error: String? = null,
    /** The search term the reader was opened with; "" from a talk page (no find bar). */
    val query: String = "",
    /** The find bar is showing (until Done). */
    val finding: Boolean = false,
    val matchCount: Int = 0,
    /** The match the find bar is on, from 0. */
    val currentMatch: Int = 0,
) {
    val matchLabel: String get() = TranscriptText.matchLabel(currentMatch, matchCount)
}

/**
 * The transcript reader. Opened from transcript search with a text id and the search term (the
 * API marks the matches), or from a talk page with the talk's catalogue number. A downloaded
 * transcript shows straight away and offline; the API's copy replaces it when it arrives.
 */
@HiltViewModel
class TranscriptViewModel @Inject constructor(
    private val repository: TalkRepository,
    private val settings: AppSettings,
    val readAloud: ReadAloud,
    @ApplicationContext private val context: Context,
    savedStateHandle: SavedStateHandle,
) : ViewModel() {

    private val _uiState = MutableStateFlow(TranscriptUiState())
    val uiState: StateFlow<TranscriptUiState> = _uiState

    val textSize: StateFlow<Int> = settings.transcriptTextSize

    // Nav args arrive already decoded by Navigation Compose — no second decode.
    private val transcriptUrl: String = savedStateHandle["transcriptUrl"] ?: ""
    private val textId: String = savedStateHandle["textId"] ?: ""
    private val query: String = (savedStateHandle.get<String>("q") ?: "").trim()
    private val catNum: String = savedStateHandle.get<String>("catNum")?.takeIf { it.isNotBlank() }
        ?: V2TalkMapper.catNumFromTranscriptUrl(transcriptUrl) ?: ""

    /** This reader's route, so the Read aloud bar can come back to it. */
    private val route: String = if (textId.isNotBlank()) Routes.text(textId, query) else Routes.transcript(transcriptUrl, catNum)

    init { load() }

    fun retry() = load()

    fun setTextSize(index: Int) = settings.setTranscriptTextSize(index)

    private fun load() {
        if (textId.isBlank() && catNum.isBlank()) {
            _uiState.value = TranscriptUiState(isLoading = false, error = "This talk has no transcript.")
            return
        }
        _uiState.value = TranscriptUiState(isLoading = true, query = query)
        viewModelScope.launch {
            val saved = if (textId.isBlank()) downloaded() else null
            if (saved != null) show(saved)
            try {
                show(repository.getTranscriptDoc(textId, catNum, query.takeIf { it.isNotEmpty() }))
            } catch (e: Exception) {
                if (saved == null) {
                    val message = if (e is OrderOnlyException) "Seminar transcripts are for Order members. Sign in with your Order account to read this one."
                                  else friendlyError(e)
                    _uiState.value = TranscriptUiState(isLoading = false, error = message, query = query)
                }
            }
        }
    }

    private fun show(doc: TranscriptDoc) {
        val count = TranscriptText.matchCount(doc.paragraphs)
        val before = _uiState.value
        _uiState.value = TranscriptUiState(
            doc = doc, isLoading = false, query = query, matchCount = count,
            finding = if (before.doc == null) count > 0 else before.finding && count > 0,
            currentMatch = before.currentMatch.coerceIn(0, maxOf(count - 1, 0)),
        )
    }

    /** The talk's downloaded transcript (plain text), if there is one. */
    private suspend fun downloaded(): TranscriptDoc? = withContext(Dispatchers.IO) {
        val file = File(DownloadWorker.transcriptFilePath(context, catNum))
        val text = if (file.exists()) file.readText() else ""
        if (text.isBlank()) null
        else TranscriptDoc(
            id = catNum, title = "Transcript", speaker = "", speakerImageUrl = "", kindLabel = "Talk transcript",
            paragraphs = TranscriptText.parsePlain(text), pdfUrl = "", webUrl = "", talkCatNum = catNum, language = "",
        )
    }

    fun nextMatch() = step(forward = true)
    fun previousMatch() = step(forward = false)

    private fun step(forward: Boolean) {
        val s = _uiState.value
        _uiState.value = s.copy(currentMatch = TranscriptText.step(s.currentMatch, s.matchCount, forward))
    }

    /** Done on the find bar: the bar goes and the matches are no longer coloured. */
    fun closeFind() {
        _uiState.value = _uiState.value.copy(finding = false)
    }

    /** Read aloud / Pause: starts at paragraph [from] (the first one on screen), or pauses and resumes. */
    fun toggleReadAloud(from: Int) {
        val doc = _uiState.value.doc ?: return
        val current = readAloud.state.value
        if (current != null && current.key == doc.id) readAloud.toggle()
        else readAloud.start(
            key = doc.id, title = doc.title, imageUrl = doc.speakerImageUrl, route = route,
            paragraphs = doc.paragraphs, from = from, languageCode = doc.language,
        )
    }
}
