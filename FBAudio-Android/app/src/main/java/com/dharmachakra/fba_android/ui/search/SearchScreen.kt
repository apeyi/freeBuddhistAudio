package com.dharmachakra.fba_android.ui.search

import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.activity.compose.BackHandler
import com.dharmachakra.fba_android.domain.PodcastRules
import com.dharmachakra.fba_android.ui.list.ListRules
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.remember
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import com.dharmachakra.fba_android.domain.model.TranscriptHit
import com.dharmachakra.fba_android.ui.components.Artwork
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Clear
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.ui.components.CompactTalkRow
import com.dharmachakra.fba_android.ui.components.FbaChip
import com.dharmachakra.fba_android.ui.components.EmptyState
import com.dharmachakra.fba_android.ui.components.ErrorMessage
import com.dharmachakra.fba_android.ui.components.FbaPrimaryButton
import com.dharmachakra.fba_android.ui.components.LoadingIndicator
import com.dharmachakra.fba_android.ui.components.metaLine
import com.dharmachakra.fba_android.ui.player.PlayerViewModel
import com.dharmachakra.fba_android.ui.theme.FbaColors

private val PageMargin = 20.dp
private const val OVERVIEW_ROWS = 3

/**
 * Search (v1.0 design): field, category chips (Audio | Speakers | Transcripts | Podcasts), the
 * language row with All languages pinned, then results grouped (Talks, Series, Speakers, ...)
 * with "See all n". Talk rows have the grey play circle. Transcripts searches inside the
 * texts (rows open the reader on the term); Podcasts searches both podcasts (rows play the episode).
 */
@Composable
fun SearchScreen(
    onTalkClick: (String) -> Unit,
    /** Series, speaker, place and collection results, routed by the caller. */
    onItemClick: (SearchResult) -> Unit = {},
    onBack: () -> Unit,
    onOpenUrl: (String) -> Unit = {},
    /** A transcript result: the text's id and the search term to highlight in the reader. */
    onTranscriptClick: (String, String) -> Unit = { _, _ -> },
    onSignIn: () -> Unit = {},
    playerViewModel: PlayerViewModel? = null,
    viewModel: SearchViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val player = playerViewModel?.uiState?.collectAsStateWithLifecycle()?.value
    val focusManager = LocalFocusManager.current
    // "See all" of one group: Back returns to all the results, not to the previous tab.
    BackHandler(enabled = state.expanded != null) { viewModel.setExpanded(null) }

    LaunchedEffect(state.navigateToCatNum) {
        state.navigateToCatNum?.let {
            onTalkClick(it)
            viewModel.clearNavigation()
        }
    }

    fun open(result: SearchResult) = if (result.isTalk) onTalkClick(result.catNum) else onItemClick(result)
    fun playId(id: String) {
        if (player?.currentTalk?.catNum == id) playerViewModel?.togglePlayPause() else playerViewModel?.playTalk(id)
    }
    val play: (SearchResult) -> Unit = { r -> playId(r.catNum) }
    val currentYear = remember { java.util.Calendar.getInstance().get(java.util.Calendar.YEAR) }

    Scaffold(contentWindowInsets = androidx.compose.foundation.layout.WindowInsets(0, 0, 0, 0)) { padding ->
        LazyColumn(
            Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(bottom = 24.dp),
        ) {
            item {
                Text("Search", fontSize = 32.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                    modifier = Modifier.padding(start = PageMargin, end = PageMargin, top = 16.dp, bottom = 14.dp))
            }
            item {
                // M3 search bar: 56 high, fully rounded.
                Row(
                    Modifier.padding(horizontal = PageMargin).fillMaxWidth().height(56.dp)
                        .clip(RoundedCornerShape(28.dp)).background(FbaColors.circle).padding(start = 16.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Default.Search, contentDescription = null, tint = FbaColors.grey700)
                    Spacer(Modifier.width(10.dp))
                    Box(Modifier.weight(1f)) {
                        if (state.query.isEmpty()) Text("Search talks, series, speakers", fontSize = 16.sp, color = FbaColors.meta)
                        BasicTextField(
                            value = state.query,
                            onValueChange = { viewModel.onQueryChanged(it) },
                            singleLine = true,
                            textStyle = TextStyle(fontSize = 16.sp, color = FbaColors.black),
                            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                            keyboardActions = KeyboardActions(onSearch = { viewModel.search(); focusManager.clearFocus() }),
                            modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Search talks, series, speakers" },
                        )
                    }
                    if (state.query.isNotEmpty()) {
                        IconButton(onClick = { viewModel.onQueryChanged("") }) { Icon(Icons.Default.Clear, contentDescription = "Clear search") }
                    }
                }
            }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = PageMargin, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(SearchCategory.entries) { c ->
                        FbaChip(c.label, selected = state.category == c) { viewModel.setCategory(c) }
                    }
                }
            }
            if (state.category == SearchCategory.AUDIO && state.languages.isNotEmpty()) item {
                // All languages stays pinned on the left; the rest scroll sideways.
                Row(Modifier.padding(start = PageMargin, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    FbaChip("All languages", selected = state.language == null) { viewModel.setLanguage(null) }
                    Box(Modifier.padding(horizontal = 8.dp).width(1.dp).height(20.dp).background(FbaColors.divider))
                    LazyRow(contentPadding = PaddingValues(end = PageMargin), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(state.languages) { l ->
                            FbaChip(l.nativeName, selected = state.language == l.code) { viewModel.setLanguage(l.code) }
                        }
                    }
                }
            }

            when (state.category) {
                SearchCategory.TRANSCRIPTS -> {
                    val t = state.transcripts
                    item(key = "t:title") {
                        Text("Transcripts", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                            modifier = Modifier.padding(start = PageMargin, end = PageMargin, top = 6.dp, bottom = 4.dp))
                    }
                    // Seminar transcripts are for Order members: everyone else is told so.
                    if (!state.isOrderMember) item(key = "t:seminars") {
                        SeminarCard(signedIn = state.signedIn, onSignIn = onSignIn)
                    }
                    when {
                        t.isLoading && t.items.isEmpty() -> item { LoadingIndicator() }
                        t.error != null -> item { ErrorMessage(t.error, onRetry = { viewModel.search() }) }
                        state.query.trim().length < 3 -> item {
                            Text("Type a word or phrase to search inside transcripts.", fontSize = 14.sp, color = FbaColors.meta,
                                modifier = Modifier.padding(horizontal = PageMargin, vertical = 12.dp))
                        }
                        t.query.isNotEmpty() && t.items.isEmpty() -> item { EmptyState("No transcripts mention \"${t.query}\"") }
                        else -> items(t.items, key = { "t|${it.id}" }) { hit ->
                            TranscriptRow(hit) { focusManager.clearFocus(); onTranscriptClick(hit.id, t.query) }
                        }
                    }
                }
                SearchCategory.PODCASTS -> {
                    val pods = state.podcasts
                    item(key = "p:title") {
                        Row(Modifier.fillMaxWidth().padding(start = PageMargin, end = PageMargin, top = 6.dp, bottom = 4.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Text("Podcasts", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = FbaColors.black, modifier = Modifier.weight(1f))
                            if (pods.items.isNotEmpty()) Text("${pods.items.size} found", fontSize = 13.sp, color = FbaColors.meta)
                        }
                    }
                    when {
                        pods.isLoading && pods.items.isEmpty() -> item { LoadingIndicator() }
                        pods.error != null -> item { ErrorMessage(pods.error, onRetry = { viewModel.search() }) }
                        state.query.trim().length < 3 -> item {
                            Text("Type a word or phrase to search The FBA Podcast and Dharmabytes.", fontSize = 14.sp, color = FbaColors.meta,
                                modifier = Modifier.padding(horizontal = PageMargin, vertical = 12.dp))
                        }
                        pods.query.isNotEmpty() && pods.items.isEmpty() -> item { EmptyState("No podcast episodes for \"${pods.query}\"") }
                        // An episode row plays the episode; it can then be opened full screen from the bar.
                        else -> items(pods.items, key = { "p|${it.id}" }) { e ->
                            val id = PodcastRules.talkId(e.id)
                            Column(Modifier.padding(horizontal = PageMargin)) {
                                CompactTalkRow(
                                    title = e.title,
                                    meta = PodcastRules.metaLine(e.speaker, e.publishedAt, ListRules.lengthLabel(e.durationSeconds), currentYear),
                                    imageUrl = e.imageUrl,
                                    onClick = { focusManager.clearFocus(); playId(id) },
                                    onPlay = if (playerViewModel != null) ({ playId(id) }) else null,
                                    isCurrent = player?.activeCatNum == id,
                                    isPlaying = player?.isPlaying == true,
                                    description = PodcastRules.rowDescription(e.description),
                                )
                                HorizontalDivider(color = FbaColors.divider)
                            }
                        }
                    }
                }
                else -> when {
                    state.isLoading && state.results.isEmpty -> item { LoadingIndicator() }
                    state.error != null && state.results.isEmpty -> item { ErrorMessage(state.error!!, onRetry = { viewModel.search() }) }
                    state.hasSearched && !state.isLoading && state.results.isEmpty -> item {
                        EmptyState(if (state.query.isBlank()) "No talks in this language yet" else "No results for \"${state.query}\"")
                    }
                    else -> {
                        val sections = when {
                            state.expanded != null -> listOf(state.expanded!!)
                            state.category == SearchCategory.SPEAKERS -> listOf(SearchFilter.SPEAKERS)
                            else -> listOf(SearchFilter.TALKS, SearchFilter.SERIES, SearchFilter.SPEAKERS, SearchFilter.PLACES, SearchFilter.COLLECTIONS)
                        }.filter { state.results.of(it).isNotEmpty() }
                        val overview = state.expanded == null && sections.size > 1
                        if (state.query.isBlank() && state.language != null && sections.isNotEmpty()) item {
                            val name = state.languages.firstOrNull { it.code == state.language }?.nativeName ?: ""
                            Text("Talks in $name", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                                modifier = Modifier.padding(horizontal = PageMargin, vertical = 8.dp))
                        }
                        for (section in sections) {
                            val all = state.results.of(section)
                            val shown = if (overview) all.take(OVERVIEW_ROWS) else all
                            if (overview || state.expanded != null) item(key = "h:$section") {
                                SectionHeader(
                                    title = section.label,
                                    seeAll = if (overview && all.size > OVERVIEW_ROWS) "See all ${all.size}" else null,
                                    back = state.expanded != null,
                                    onSeeAll = { viewModel.setExpanded(section) },
                                    onBack = { viewModel.setExpanded(null) },
                                )
                            }
                            items(shown, key = { "$section|${it.path}|${it.catNum}" }) { r ->
                                Column(Modifier.padding(horizontal = PageMargin)) {
                                    CompactTalkRow(
                                        title = r.title.replaceFirstChar { it.uppercase() },
                                        meta = r.metaLine(),
                                        imageUrl = r.imageUrl,
                                        onClick = { focusManager.clearFocus(); open(r) },
                                        onPlay = if (r.isTalk && playerViewModel != null) ({ play(r) }) else null,
                                        isCurrent = r.isTalk && player?.activeCatNum == r.catNum,
                                        isPlaying = player?.isPlaying == true,
                                    )
                                    HorizontalDivider(color = FbaColors.divider)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}


@Composable
private fun SectionHeader(title: String, seeAll: String?, back: Boolean, onSeeAll: () -> Unit, onBack: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(start = PageMargin, end = PageMargin, top = 14.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(title, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = FbaColors.black, modifier = Modifier.weight(1f))
        val action = if (back) "All results" else seeAll
        if (action != null) {
            Text(action, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable(role = Role.Button, onClick = if (back) onBack else onSeeAll).padding(vertical = 6.dp))
        }
    }
}

/** The card above transcript results (Dharmachakra's wording, 20 Oct). */
@Composable
private fun SeminarCard(signedIn: Boolean, onSignIn: () -> Unit) {
    Column(
        Modifier.padding(horizontal = PageMargin, vertical = 8.dp).fillMaxWidth().clip(RoundedCornerShape(12.dp))
            .background(MaterialTheme.colorScheme.secondaryContainer).padding(16.dp),
    ) {
        Text("Seminar transcripts", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = FbaColors.black)
        Text(
            if (signedIn) "Seminar transcripts are for Order members."
            else "All lecture transcripts in the archive are included by default. Sangharakshita's seminar transcripts are also available to Order members. Sign in to include them in your results.",
            fontSize = 13.sp, lineHeight = 18.sp, color = FbaColors.grey700, modifier = Modifier.padding(top = 4.dp),
        )
        if (!signedIn) {
            Text("Sign in", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.padding(top = 4.dp).clickable(role = Role.Button, onClick = onSignIn).padding(vertical = 6.dp))
        }
    }
}

/** A transcript result: speaker image, title, "Speaker · Talk transcript", and the passage with the term in the page colour. */
@Composable
private fun TranscriptRow(hit: TranscriptHit, onClick: () -> Unit) {
    val accent = MaterialTheme.colorScheme.primary
    Column(Modifier.clickable(onClick = onClick).padding(horizontal = PageMargin)) {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
            Artwork(url = hit.imageUrl, modifier = Modifier.size(56.dp).clip(RoundedCornerShape(8.dp)))
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(hit.title, fontSize = 16.sp, lineHeight = 20.sp, fontWeight = FontWeight.Medium, color = FbaColors.black)
                Text(listOf(hit.speaker, hit.kindLabel).filter { it.isNotBlank() }.joinToString(" · "),
                    fontSize = 13.sp, color = FbaColors.meta, modifier = Modifier.padding(top = 2.dp))
                if (hit.excerpt.text.isNotBlank()) {
                    val excerpt = remember(hit.excerpt, accent) {
                        buildAnnotatedString {
                            append(hit.excerpt.text)
                            hit.excerpt.marks.forEach { m ->
                                addStyle(SpanStyle(color = accent, fontWeight = FontWeight.Medium), m.start, m.end)
                            }
                        }
                    }
                    Text(excerpt, fontSize = 13.sp, lineHeight = 18.sp, color = FbaColors.grey700, maxLines = 3,
                        overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp))
                }
            }
        }
        HorizontalDivider(color = FbaColors.divider)
    }
}
