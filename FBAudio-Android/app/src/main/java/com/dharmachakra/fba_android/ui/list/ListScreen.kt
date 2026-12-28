package com.dharmachakra.fba_android.ui.list

import android.content.Intent
import android.net.Uri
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.outlined.FileDownload
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dharmachakra.fba_android.domain.model.ListSort
import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.ui.components.FbaChip
import com.dharmachakra.fba_android.ui.components.FbaTextTabs
import com.dharmachakra.fba_android.ui.components.TileArt
import com.dharmachakra.fba_android.ui.components.TileArtwork
import com.dharmachakra.fba_android.ui.components.TileIcons
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import com.dharmachakra.fba_android.ui.components.Artwork
import com.dharmachakra.fba_android.ui.components.CompactTalkRow
import com.dharmachakra.fba_android.ui.components.EmptyState
import com.dharmachakra.fba_android.ui.components.ErrorMessage
import com.dharmachakra.fba_android.ui.components.FbaPrimaryButton
import com.dharmachakra.fba_android.ui.components.LoadingIndicator
import com.dharmachakra.fba_android.ui.components.SupportFbaButton
import com.dharmachakra.fba_android.ui.components.ToolCircle
import com.dharmachakra.fba_android.ui.components.metaLine
import com.dharmachakra.fba_android.ui.player.PlaybackMath
import com.dharmachakra.fba_android.ui.player.PlayerViewModel
import com.dharmachakra.fba_android.ui.theme.FbaColors
import com.dharmachakra.fba_android.ui.theme.PageColorScope
import com.dharmachakra.fba_android.ui.theme.PageTheme

private val PageMargin = 20.dp

/**
 * A list of talks, series or index entries (v1.0 design): a grey label (PLACE, YEAR, SPEAKER,
 * COLLECTION), the title and talk count, then compact rows whose grey play circle plays the talk
 * in the Now Playing bar. Series get their own page, built like a talk page.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ListScreen(
    onItemClick: (SearchResult) -> Unit,
    onDonateClick: () -> Unit,
    onBack: () -> Unit,
    playerViewModel: PlayerViewModel? = null,
    onSpeakerClick: (String) -> Unit = {},
    onYearClick: (Int) -> Unit = {},
    viewModel: ListViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val player = playerViewModel?.uiState?.collectAsStateWithLifecycle()?.value
    val nowPlaying = player?.activeCatNum
    val listState = rememberLazyListState()
    // Series: the title moves into the bar once the page title has scrolled away.
    val titleInBar by remember { derivedStateOf { listState.firstVisibleItemIndex > 0 } }
    var showMore by remember { mutableStateOf(false) }
    // Series: Talks | More series. Top-level collections: the talks open from the "All ... talks" link.
    var seriesTab by rememberSaveable { mutableIntStateOf(0) }
    var showAllTalks by rememberSaveable { mutableStateOf(false) }
    var showAllSeries by rememberSaveable { mutableStateOf(false) }
    val hasMoreSeries = state.isSeries && state.moreSeries.isNotEmpty()
    val onMoreSeriesTab = hasMoreSeries && seriesTab == 1
    val talksHidden = state.children.isNotEmpty() && !showAllTalks

    val playingIndex = if (player?.isPlaying == true) state.items.indexOfFirst { it.catNum == nowPlaying } else -1
    val playRow: (SearchResult) -> Unit = { item ->
        if (nowPlaying == item.catNum) playerViewModel?.togglePlayPause() else playerViewModel?.playTalk(item.catNum)
    }

    PageColorScope(if (state.isSeries && state.hasRemaster) PageTheme.REMASTERED else PageTheme.HOURLY) {
        Scaffold(
            contentWindowInsets = androidx.compose.foundation.layout.WindowInsets(0, 0, 0, 0),
            topBar = {
                Column {
                    Row(
                        Modifier.fillMaxWidth().height(54.dp).padding(start = 12.dp, end = 20.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        IconButton(onClick = onBack, modifier = Modifier.size(40.dp)) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back", tint = FbaColors.black)
                        }
                        if (state.isSeries && titleInBar) {
                            Text(state.title, fontSize = 16.sp, fontWeight = FontWeight.Medium, maxLines = 1,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(start = 8.dp))
                            TextButton(onClick = { state.items.firstOrNull()?.let(playRow) }) {
                                Icon(Icons.Default.PlayArrow, null, modifier = Modifier.size(18.dp))
                                Text("Play all", fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                    if (state.isSeries && titleInBar) HorizontalDivider(color = FbaColors.divider)
                }
            },
        ) { padding ->
            when {
                state.isLoading -> LoadingIndicator(Modifier.padding(padding))
                state.error != null -> ErrorMessage(state.error!!, onRetry = { viewModel.load() }, modifier = Modifier.padding(padding))
                else -> LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize().padding(padding),
                    contentPadding = PaddingValues(start = PageMargin, end = PageMargin, bottom = 24.dp),
                ) {
                    if (state.isSeries) {
                        item { SeriesHeader(state, playingIndex, playRow, onSpeakerClick, onYearClick, onDonateClick, { viewModel.downloadAll() }, { showMore = true }) }
                        item {
                            if (hasMoreSeries) {
                                FbaTextTabs(
                                    listOf("Talks (${state.items.size})", ListRules.moreSeriesTab(state.speakers)),
                                    selected = seriesTab, onSelect = { seriesTab = it }, modifier = Modifier.padding(bottom = 6.dp),
                                )
                            } else {
                                Text("Talks (${state.items.size})", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                                    modifier = Modifier.padding(bottom = 8.dp))
                            }
                        }
                    } else {
                        item { ListHeader(state, onItemClick, showAllTalks, { showAllTalks = true }, { viewModel.setSort(it) }) }
                    }
                    if (onMoreSeriesTab) {
                        val shown = if (showAllSeries) state.moreSeries else state.moreSeries.take(ListRules.MORE_SERIES_SHOWN)
                        itemsIndexed(shown, key = { _, it -> "more|${it.catNum}" }) { index, item ->
                            if (index > 0) HorizontalDivider(color = FbaColors.divider)
                            CompactTalkRow(
                                title = item.title,
                                meta = listOfNotNull(
                                    item.talkCount.takeIf { it > 0 }?.let { ListRules.talksLabel(it) },
                                    item.year.takeIf { it > 0 }?.toString(),
                                ).joinToString(" · "),
                                imageUrl = item.imageUrl,
                                onClick = { onItemClick(item) },
                                thumbWidth = 84.dp,
                                thumbHeight = 56.dp,
                            )
                        }
                        if (!showAllSeries && state.moreSeries.size > ListRules.MORE_SERIES_SHOWN) {
                            item {
                                Text("See all series by ${state.speaker}", fontSize = 15.sp, fontWeight = FontWeight.Medium,
                                    color = MaterialTheme.colorScheme.primary,
                                    modifier = Modifier.padding(vertical = 14.dp).clickable(role = Role.Button) { showAllSeries = true })
                            }
                        }
                    }
                    val rows = if (onMoreSeriesTab || talksHidden) emptyList() else state.items
                    if (state.items.isEmpty() && state.children.isEmpty()) {
                        item { EmptyState("No talks found", Modifier.height(200.dp)) }
                    }
                    itemsIndexed(rows, key = { _, it -> "${it.path}|${it.catNum}" }) { index, item ->
                        if (index >= state.items.size - 6) {
                            LaunchedEffect(state.items.size) { viewModel.loadMore() }
                        }
                        if (index > 0) HorizontalDivider(color = FbaColors.divider)
                        val isTalk = !item.isSeries && !item.isCollection && !item.isBrowseLink
                        if (state.isSeries) {
                            SeriesRow(index, item, state, isCurrent = nowPlaying == item.catNum,
                                isPlaying = player?.isPlaying == true, onClick = { onItemClick(item) }, onPlay = { playRow(item) })
                        } else {
                            CompactTalkRow(
                                title = item.title.replaceFirstChar { it.uppercase() },
                                meta = item.metaLine(),
                                imageUrl = item.imageUrl,
                                onClick = { onItemClick(item) },
                                onPlay = if (isTalk && playerViewModel != null) ({ playRow(item) }) else null,
                                isCurrent = isTalk && nowPlaying == item.catNum,
                                isPlaying = player?.isPlaying == true,
                            )
                        }
                    }
                    if (state.isLoadingMore) {
                        item {
                            Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                        }
                    }
                    item { SupportFbaButton(onDonateClick, Modifier.padding(top = 20.dp)) }
                }
            }
        }

        if (showMore) {
            val context = LocalContext.current
            val clipboard = LocalClipboardManager.current
            ModalBottomSheet(onDismissRequest = { showMore = false }) {
                Column(Modifier.navigationBarsPadding().padding(bottom = 8.dp)) {
                    ListItem(headlineContent = { Text("Copy link") }, modifier = Modifier.clickable {
                        clipboard.setText(AnnotatedString(seriesUrl(state.catNum))); showMore = false
                    })
                    if (state.speaker.isNotBlank()) {
                        ListItem(headlineContent = { Text("Go to speaker") }, modifier = Modifier.clickable {
                            showMore = false; onSpeakerClick(state.speaker)
                        })
                    }
                }
            }
        }
    }
}

private fun seriesUrl(catNum: String) = "https://www.freebuddhistaudio.com/series/details?num=${Uri.encode(catNum)}"

/**
 * PLACE / YEAR / SPEAKER label, the title (26 Bold) and the number of talks, then the sort chips.
 * Collections add their generated artwork, the "In ..." link to the parent and, on a top-level
 * collection, its sub-collections as tiles with the talks behind an "All ... talks" link.
 */
@Composable
private fun ListHeader(
    state: ListUiState,
    onItemClick: (SearchResult) -> Unit,
    showAllTalks: Boolean,
    onShowAllTalks: () -> Unit,
    onSort: (ListSort) -> Unit,
) {
    val isCollection = state.label == "COLLECTION"
    Column(Modifier.padding(top = 4.dp, bottom = 10.dp)) {
        if (isCollection && state.slug.isNotBlank()) {
            // A top-level collection keeps its Home tile's colours; the rest step through the rainbow. The icon is the tapped tile's.
            val home = TileArt.homeTileFor(state.slug)
            val asChild = state.indexInParent >= 0
            val assets = LocalContext.current.assets
            val icon = remember(state.slug) { TileIcons.forHeader(assets, state.slug) }
            TileArtwork(
                home?.colors
                    ?: if (asChild) TileArt.childColors(state.parentSlug, state.indexInParent) else TileArt.rainbowAt(0, TileArt.startFor(state.slug)),
                modifier = Modifier.fillMaxWidth().height(160.dp).clip(RoundedCornerShape(16.dp)),
                icon = icon,
                wash = home?.wash ?: TileArt.washAt(if (asChild) state.indexInParent else TileArt.startFor(state.slug)),
            )
            Spacer(Modifier.height(16.dp))
        }
        if (state.label.isNotBlank()) {
            Text(state.label, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = FbaColors.meta, letterSpacing = 0.8.sp)
        }
        Text(state.title.replaceFirstChar { it.uppercase() }, fontSize = 26.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold, color = FbaColors.black)
        if (state.description.isNotBlank()) {
            Spacer(Modifier.height(6.dp))
            Text(state.description, fontSize = 15.sp, lineHeight = 22.sp, color = FbaColors.black, maxLines = 4, overflow = TextOverflow.Ellipsis)
        }
        if (state.parentSlug.isNotBlank() && state.parentTitle.isNotBlank()) {
            Spacer(Modifier.height(4.dp))
            Text("In ${state.parentTitle}", fontSize = 14.sp, color = FbaColors.meta, textDecoration = TextDecoration.Underline,
                modifier = Modifier.clickable(role = Role.Button) {
                    onItemClick(SearchResult(catNum = state.parentSlug, title = state.parentTitle, speaker = "", imageUrl = "",
                        path = "/collection/${state.parentSlug}"))
                })
        }
        if (state.children.isNotEmpty()) {
            Spacer(Modifier.height(4.dp))
            Text(if (state.children.size == 1) "1 collection" else "${state.children.size} collections", fontSize = 14.sp, color = FbaColors.meta)
            Spacer(Modifier.height(14.dp))
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                state.children.chunked(2).forEachIndexed { row, pair ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        pair.forEachIndexed { col, child ->
                            val index = row * 2 + col
                            TileArtwork(
                                TileArt.childColors(state.slug, index),
                                modifier = Modifier.weight(1f).height(110.dp).clip(RoundedCornerShape(14.dp))
                                    .clickable(role = Role.Button) {
                                        TileIcons.tapped(child.catNum, null)   // these tiles carry no icon
                                        onItemClick(child)
                                    },
                                wash = TileArt.washAt(index),
                                title = child.title.replaceFirstChar { it.uppercase() },
                            )
                        }
                        if (pair.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
            }
            if (!showAllTalks && state.totalItems > 0) {
                Text("All ${state.title} talks", fontSize = 15.sp, fontWeight = FontWeight.Medium,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.padding(top = 16.dp).clickable(role = Role.Button, onClick = onShowAllTalks))
            }
        }
        if (state.totalItems > 0 && (state.children.isEmpty() || showAllTalks)) {
            Spacer(Modifier.height(if (state.children.isEmpty()) 4.dp else 18.dp))
            Text(ListRules.countLabel(state.source, state.totalItems), fontSize = 14.sp, color = FbaColors.meta)
            if (state.sortOptions.isNotEmpty()) {
                Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.sortOptions.forEach { option ->
                        FbaChip(option.label, selected = option == state.sort, onClick = { onSort(option) })
                    }
                }
            }
        }
    }
}

/**
 * Series page header (SPEC "Series page"): artwork, SERIES label, title, speaker, "7 talks ·
 * 1967", Play all or Resume Talk n (with "Play from the start"), tools, description.
 */
@Composable
private fun SeriesHeader(
    state: ListUiState,
    /** The talk of this series that is playing now, or -1. */
    playingIndex: Int,
    play: (SearchResult) -> Unit,
    onSpeakerClick: (String) -> Unit,
    onYearClick: (Int) -> Unit,
    onDonateClick: () -> Unit,
    onDownloadAll: () -> Unit,
    onMore: () -> Unit,
) {
    val context = LocalContext.current
    val resume = state.seriesResume
    Column(Modifier.padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Artwork(
            url = state.bannerUrl.ifBlank { state.imageUrl },
            aspect = 362f / 240f,
            modifier = Modifier.fillMaxWidth().height(240.dp).clip(RoundedCornerShape(16.dp)),
        )
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("SERIES", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = FbaColors.meta, letterSpacing = 0.8.sp)
            Text(state.title, fontSize = 24.sp, lineHeight = 30.sp, fontWeight = FontWeight.Bold, color = FbaColors.black)
            // Up to three speakers, each its own link; four or more read "Various" (no link).
            val names = ListRules.seriesSpeakers(state.speakers.ifEmpty { listOf(state.speaker) })
            names.forEach { name ->
                val link = name != "Various" || state.speakers.size <= 1
                Text(name, fontSize = 17.sp, fontWeight = FontWeight.Medium, color = FbaColors.nearBlack,
                    textDecoration = if (link) TextDecoration.Underline else TextDecoration.None,
                    modifier = if (link) Modifier.clickable(role = Role.Button) { onSpeakerClick(name) } else Modifier)
            }
            Row {
                Text(listOfNotNull(ListRules.talksLabel(state.items.size), ListRules.lengthLabel(state.seriesSeconds)).joinToString(" · "),
                    fontSize = 14.sp, color = FbaColors.meta)
                if (state.year > 0) {
                    Text(" · ", fontSize = 14.sp, color = FbaColors.meta)
                    Text(state.year.toString(), fontSize = 14.sp, color = FbaColors.meta, textDecoration = TextDecoration.Underline,
                        modifier = Modifier.clickable(role = Role.Button) { onYearClick(state.year) })
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (playingIndex >= 0) {
                FbaPrimaryButton("Pause Talk ${playingIndex + 1}", { play(state.items[playingIndex]) },
                    icon = Icons.Default.Pause, shape = RoundedCornerShape(12.dp))
            } else if (resume != null) {
                FbaPrimaryButton("Resume Talk ${resume.index + 1}", { play(state.items[resume.index]) },
                    icon = Icons.Default.PlayArrow, shape = RoundedCornerShape(12.dp))
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    val left = resume.remainingSeconds?.let { PlaybackMath.timeLeftLabel(it) }
                    Text(listOfNotNull(state.items[resume.index].title, left).joinToString(" · "),
                        fontSize = 14.sp, color = FbaColors.meta, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("Play from the start", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = FbaColors.nearBlack,
                        textDecoration = TextDecoration.Underline,
                        modifier = Modifier.padding(top = 2.dp).clickable(role = Role.Button) { state.items.firstOrNull()?.let(play) })
                }
            } else {
                FbaPrimaryButton("Play all", { state.items.firstOrNull()?.let(play) },
                    icon = Icons.Default.PlayArrow, shape = RoundedCornerShape(12.dp))
            }
            Row(Modifier.fillMaxWidth().padding(top = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
                val downloadLabel = ListRules.seriesDownloadLabel(state.items.size, state.downloadedCount, state.isDownloading)
                val allDownloaded = downloadLabel == "Downloaded"
                ToolCircle(downloadLabel, onClick = { if (!allDownloaded && !state.isDownloading) onDownloadAll() },
                    icon = if (allDownloaded) Icons.Default.CheckCircle else Icons.Outlined.FileDownload,
                    contentDescription = when {
                        allDownloaded -> "All talks downloaded"
                        state.isDownloading -> "Downloading, $downloadLabel talks"
                        else -> "Download all talks"
                    })
                ToolCircle("Donate", onClick = onDonateClick, icon = Icons.Default.Favorite, iconTint = MaterialTheme.colorScheme.primary)
                ToolCircle("Share", onClick = {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, "${state.title}\n${seriesUrl(state.catNum)}")
                    }
                    context.startActivity(Intent.createChooser(send, "Share series"))
                }, icon = Icons.Default.Share)
                ToolCircle("More", onClick = onMore, icon = Icons.Default.MoreVert, contentDescription = "More options")
            }
        }
        if (state.description.isNotBlank()) {
            var expanded by remember { mutableStateOf(false) }
            var overflows by remember { mutableStateOf(false) }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(state.description, fontSize = 16.sp, lineHeight = 24.sp, color = FbaColors.black,
                    maxLines = if (expanded) Int.MAX_VALUE else 4, overflow = TextOverflow.Ellipsis,
                    onTextLayout = { if (!expanded) overflows = it.hasVisualOverflow })
                if (overflows || expanded) {
                    Text(if (expanded) "Show less" else "Read more", fontSize = 15.sp, fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.primary, modifier = Modifier.clickable { expanded = !expanded })
                }
            }
        }
    }
}

/** Series row: 84 x 56 image, title, "Talk 1" (speaker added when the series has several). */
@Composable
private fun SeriesRow(index: Int, item: SearchResult, state: ListUiState, isCurrent: Boolean, isPlaying: Boolean,
                      onClick: () -> Unit, onPlay: () -> Unit) {
    val saved = state.saved[item.catNum]
    val progress = SeriesProgress.state(saved)
    val oneSpeaker = state.items.map { it.speaker }.distinct().size <= 1
    val parts = buildList {
        add("Talk ${index + 1}")
        if (!oneSpeaker && item.speaker.isNotBlank()) add(item.speaker)
        when (progress) {
            SeriesProgress.State.LISTENED -> add("Listened")
            SeriesProgress.State.IN_PROGRESS -> saved?.let { s ->
                PlaybackMath.timeLeftLabel((s.totalSeconds - (s.positionMs / 1000).toInt()).coerceAtLeast(0))?.let(::add)
            }
            else -> ListRules.lengthLabel(item.durationSeconds)?.let(::add)
        }
    }
    CompactTalkRow(
        title = item.title,
        meta = parts.joinToString(" · "),
        imageUrl = item.imageUrl,
        onClick = onClick,
        onPlay = onPlay,
        isCurrent = isCurrent,
        isPlaying = isPlaying,
        listened = progress == SeriesProgress.State.LISTENED,
        thumbWidth = 84.dp,
        thumbHeight = 56.dp,
    )
}
