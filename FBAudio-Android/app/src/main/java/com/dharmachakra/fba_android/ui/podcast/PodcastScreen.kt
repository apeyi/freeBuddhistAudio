package com.dharmachakra.fba_android.ui.podcast

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.widget.Toast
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Podcasts
import androidx.compose.material.icons.filled.RssFeed
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dharmachakra.fba_android.domain.PodcastRules
import com.dharmachakra.fba_android.domain.model.Podcast
import com.dharmachakra.fba_android.ui.components.Artwork
import com.dharmachakra.fba_android.ui.components.CompactTalkRow
import com.dharmachakra.fba_android.ui.components.ErrorMessage
import com.dharmachakra.fba_android.ui.components.FbaPrimaryButton
import com.dharmachakra.fba_android.ui.components.LoadingIndicator
import com.dharmachakra.fba_android.ui.list.ListRules
import com.dharmachakra.fba_android.ui.player.PlayerViewModel
import com.dharmachakra.fba_android.ui.theme.FbaColors
import java.time.LocalDate

private val PageMargin = 20.dp

/**
 * Podcast page (v1.0 design): cover, PODCAST label, title and tagline; "Play latest episode" and
 * "Follow"; where else it can be followed; then the episodes, newest first, each with a play
 * circle. Episodes play in the Now Playing bar like talks.
 */
@Composable
fun PodcastScreen(
    onBack: () -> Unit,
    onOpenUrl: (String) -> Unit,
    playerViewModel: PlayerViewModel,
    viewModel: PodcastViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val player by playerViewModel.uiState.collectAsStateWithLifecycle()
    val year = LocalDate.now().year
    val podcast = state.podcast

    fun play(episodeId: String) {
        val id = PodcastRules.talkId(episodeId)
        if (player.currentTalk?.catNum == id) playerViewModel.togglePlayPause() else playerViewModel.playTalk(id)
    }

    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        Row(Modifier.fillMaxWidth().padding(start = 8.dp, top = 4.dp)) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back", tint = FbaColors.black) }
        }
        when {
            state.isLoading && podcast == null -> LoadingIndicator()
            podcast == null -> ErrorMessage(state.error ?: "This podcast could not be loaded.", onRetry = { viewModel.retry() })
            else -> LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
                item(key = "header") {
                    Header(
                        podcast = podcast,
                        canPlay = state.episodes.isNotEmpty(),
                        followed = state.followed,
                        onPlayLatest = { state.episodes.firstOrNull()?.let { playerViewModel.playTalk(PodcastRules.talkId(it.id)) } },
                        onFollow = { viewModel.showFollowSheet(true) },
                    )
                }
                if (state.error != null && state.episodes.isEmpty()) item { ErrorMessage(state.error!!, onRetry = { viewModel.retry() }) }
                items(state.episodes, key = { it.id }) { e ->
                    val id = PodcastRules.talkId(e.id)
                    Column(Modifier.padding(horizontal = PageMargin)) {
                        CompactTalkRow(
                            title = e.title,
                            meta = PodcastRules.metaLine(e.speaker, e.publishedAt, ListRules.lengthLabel(e.durationSeconds), year),
                            imageUrl = e.imageUrl.ifBlank { podcast.imageUrl },
                            onClick = { play(e.id) },
                            onPlay = { play(e.id) },
                            isCurrent = player.activeCatNum == id,
                            isPlaying = player.isPlaying,
                        )
                        HorizontalDivider(color = FbaColors.divider)
                    }
                }
                if (state.canLoadMore && state.episodes.isNotEmpty()) item(key = "more") {
                    // Older episodes load as the end of the list comes into view.
                    LaunchedEffect(state.episodes.size) { viewModel.loadMore() }
                    Box(Modifier.fillMaxWidth().height(64.dp), contentAlignment = Alignment.Center) { LoadingIndicator() }
                }
            }
        }
    }

    if (state.showFollowSheet && podcast != null) {
        FollowSheet(
            podcast = podcast,
            followed = state.followed,
            onFollowedChange = viewModel::setFollowed,
            onOpenUrl = onOpenUrl,
            onDismiss = { viewModel.showFollowSheet(false) },
        )
    }
}

@Composable
private fun Header(podcast: Podcast, canPlay: Boolean, followed: Boolean, onPlayLatest: () -> Unit, onFollow: () -> Unit) {
    val accent = MaterialTheme.colorScheme.primary
    Column(Modifier.padding(horizontal = PageMargin)) {
        Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Artwork(podcast.imageUrl, modifier = Modifier.size(104.dp).clip(RoundedCornerShape(12.dp)))
            Spacer(Modifier.width(16.dp))
            Column(Modifier.weight(1f)) {
                Text("PODCAST", fontSize = 12.sp, fontWeight = FontWeight.Medium, letterSpacing = 0.8.sp, color = FbaColors.meta)
                Text(podcast.title, fontSize = 22.sp, lineHeight = 27.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                    modifier = Modifier.padding(top = 2.dp).semantics { heading() })
                if (podcast.tagline.isNotBlank()) {
                    Text(podcast.tagline, fontSize = 14.sp, lineHeight = 18.sp, color = FbaColors.grey700, modifier = Modifier.padding(top = 4.dp))
                }
            }
        }
        Row(Modifier.padding(top = 18.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            if (canPlay) FbaPrimaryButton("Play latest episode", onPlayLatest, Modifier.weight(1f), shape = RoundedCornerShape(12.dp))
            Box(
                Modifier.height(48.dp).clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.secondaryContainer)
                    .clickable(role = Role.Button, onClick = onFollow).padding(horizontal = 20.dp),
                contentAlignment = Alignment.Center,
            ) { Text(if (followed) "Following" else "Follow", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = accent) }
        }
        Text(
            "Follow in Apple Podcasts, Spotify or YouTube, or by RSS. New episodes also appear here.",
            fontSize = 13.sp, lineHeight = 18.sp, color = FbaColors.meta, modifier = Modifier.padding(top = 12.dp),
        )
        Text("Episodes", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
            modifier = Modifier.padding(top = 18.dp, bottom = 4.dp).semantics { heading() })
    }
}

/** Follow sheet: the other places to follow the podcast, Copy RSS link, and following in this app. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FollowSheet(
    podcast: Podcast,
    followed: Boolean,
    onFollowedChange: (Boolean) -> Unit,
    onOpenUrl: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val accent = MaterialTheme.colorScheme.primary
    val context = LocalContext.current
    ModalBottomSheet(
        onDismissRequest = onDismiss, containerColor = FbaColors.white,
        sheetState = androidx.compose.material3.rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(Modifier.padding(horizontal = PageMargin).navigationBarsPadding().padding(bottom = 12.dp)) {
            Row(Modifier.padding(bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Artwork(podcast.imageUrl, modifier = Modifier.size(44.dp).clip(RoundedCornerShape(8.dp)))
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f)) {
                    Text("Follow ${podcast.title}", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = FbaColors.black)
                    if (podcast.tagline.isNotBlank()) Text(podcast.tagline, fontSize = 13.sp, color = FbaColors.meta)
                }
                Text("Done", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = accent,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = onDismiss).padding(8.dp))
            }
            HorizontalDivider(color = FbaColors.divider)
            if (podcast.appleUrl.isNotBlank()) ServiceRow(Icons.Default.Podcasts, "Apple Podcasts", "Opens Apple Podcasts") { onOpenUrl(podcast.appleUrl) }
            if (podcast.spotifyUrl.isNotBlank()) ServiceRow(Icons.Default.GraphicEq, "Spotify", "Opens Spotify") { onOpenUrl(podcast.spotifyUrl) }
            if (podcast.youtubeUrl.isNotBlank()) ServiceRow(Icons.Default.SmartDisplay, "YouTube", "Opens the ${podcast.title.removePrefix("The ")} playlist") { onOpenUrl(podcast.youtubeUrl) }
            if (podcast.rssUrl.isNotBlank()) ServiceRow(Icons.Default.RssFeed, "Copy RSS link", "For any other podcast app", trailing = Icons.Default.ContentCopy) {
                val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                clipboard.setPrimaryClip(ClipData.newPlainText("RSS link", podcast.rssUrl))
                Toast.makeText(context, "RSS link copied", Toast.LENGTH_SHORT).show()
            }
            // The whole row is the switch, so the label can be tapped too.
            Row(
                Modifier.fillMaxWidth().padding(top = 4.dp)
                    .toggleable(value = followed, role = Role.Switch, onValueChange = onFollowedChange).padding(vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f).padding(end = 12.dp)) {
                    Text("Follow in this app", fontSize = 16.sp, color = FbaColors.black)
                    Text("New episodes appear first in Explore and on My FBA", fontSize = 13.sp, color = FbaColors.meta)
                }
                Switch(
                    checked = followed, onCheckedChange = null,
                    colors = SwitchDefaults.colors(checkedTrackColor = accent, checkedThumbColor = FbaColors.white),
                )
            }
        }
    }
}

@Composable
private fun ServiceRow(icon: ImageVector, title: String, sub: String, trailing: ImageVector = Icons.AutoMirrored.Filled.OpenInNew, onClick: () -> Unit) {
    Column(Modifier.clickable(role = Role.Button, onClick = onClick)) {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            // Service logos are still to be supplied: a plain symbol in the grey square until then.
            Box(Modifier.size(32.dp).clip(RoundedCornerShape(8.dp)).background(FbaColors.circle), contentAlignment = Alignment.Center) {
                Icon(icon, contentDescription = null, tint = FbaColors.grey700, modifier = Modifier.size(20.dp))
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(title, fontSize = 16.sp, color = FbaColors.black)
                Text(sub, fontSize = 13.sp, color = FbaColors.meta)
            }
            Icon(trailing, contentDescription = null, tint = FbaColors.meta, modifier = Modifier.size(20.dp))
        }
        HorizontalDivider(color = FbaColors.divider)
    }
}
