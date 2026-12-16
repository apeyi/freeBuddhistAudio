package com.dharmachakra.fba_android.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dharmachakra.fba_android.domain.model.SearchResult
import com.dharmachakra.fba_android.player.UpNextController
import com.dharmachakra.fba_android.player.UpNextRules
import com.dharmachakra.fba_android.ui.components.Artwork
import com.dharmachakra.fba_android.ui.theme.FbaColors
import com.dharmachakra.fba_android.ui.theme.PageColorScope
import com.dharmachakra.fba_android.ui.theme.PageTheme

/**
 * Up next (SPEC "Up next (talk finished) with support ask"): slides up when a talk ends, with the
 * next talk, Play now / Not now, now and then the support box, and two more related talks. Gold
 * after a remastered talk, the colour of the hour otherwise.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UpNextSheet(
    state: UpNextController.State,
    onPlayNow: () -> Unit,
    onNotNow: () -> Unit,
    onTalkClick: (String) -> Unit,
    onSupport: () -> Unit,
) {
    PageColorScope(if (state.remastered) PageTheme.REMASTERED else PageTheme.HOURLY) {
        ModalBottomSheet(onDismissRequest = onNotNow, containerColor = Color.White) {
            Column(
                Modifier.navigationBarsPadding().padding(horizontal = 20.dp).padding(bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Column {
                    Text("Up next", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                        modifier = Modifier.semantics { heading() })
                    UpNextRules.countdownLabel(state.secondsLeft)?.let {
                        Text(it, fontSize = 13.sp, color = FbaColors.meta)
                    }
                }
                TalkLine(state.next, imageWidth = 96, imageHeight = 64, titleSize = 16) { onTalkClick(state.next.catNum) }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    SheetButton("Play now", MaterialTheme.colorScheme.primary, FbaColors.white, Modifier.weight(1f), onPlayNow)
                    SheetButton("Not now", FbaColors.circle, FbaColors.black, Modifier.weight(1f), onNotNow)
                }
                if (state.showSupport) {
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                            .background(MaterialTheme.colorScheme.secondaryContainer).padding(14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Icon(Icons.Default.Favorite, contentDescription = null, tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(22.dp))
                        Column(Modifier.weight(1f)) {
                            Text("Did this talk help you?", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = FbaColors.black)
                            Text(
                                "Free Buddhist Audio is available to everyone, thanks to people who give. Help us keep it free!",
                                fontSize = 12.sp, lineHeight = 16.sp, color = FbaColors.nearBlack,
                            )
                        }
                        Box(
                            Modifier.height(48.dp).clip(RoundedCornerShape(10.dp)).background(MaterialTheme.colorScheme.primary)
                                .clickable(role = Role.Button, onClick = onSupport).padding(horizontal = 14.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text("Support", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = FbaColors.white)
                        }
                    }
                }
                if (state.more.isNotEmpty()) {
                    Text("More related talks", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = FbaColors.black,
                        modifier = Modifier.semantics { heading() })
                    state.more.forEach { talk ->
                        TalkLine(talk, imageWidth = 64, imageHeight = 44, titleSize = 14) { onTalkClick(talk.catNum) }
                    }
                }
            }
        }
    }
}

@Composable
private fun TalkLine(talk: SearchResult, imageWidth: Int, imageHeight: Int, titleSize: Int, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onClick),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Artwork(
            url = talk.imageUrl,
            aspect = imageWidth.toFloat() / imageHeight,
            modifier = Modifier.size(imageWidth.dp, imageHeight.dp).clip(RoundedCornerShape(8.dp)),
        )
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(talk.title, fontSize = titleSize.sp, lineHeight = (titleSize + 4).sp, fontWeight = FontWeight.Medium,
                color = FbaColors.black, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val meta = listOfNotNull(talk.speaker.takeIf { it.isNotBlank() }, talk.year.takeIf { it > 0 }?.toString()).joinToString(" · ")
            if (meta.isNotBlank()) Text(meta, fontSize = 12.sp, color = FbaColors.meta, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun SheetButton(label: String, background: Color, textColor: Color, modifier: Modifier, onClick: () -> Unit) {
    Box(
        modifier.height(48.dp).clip(RoundedCornerShape(12.dp)).background(background).clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = textColor)
    }
}
