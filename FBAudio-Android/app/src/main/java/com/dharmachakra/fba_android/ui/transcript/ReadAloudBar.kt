package com.dharmachakra.fba_android.ui.transcript

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dharmachakra.fba_android.player.ReadAloud
import com.dharmachakra.fba_android.ui.components.Artwork
import com.dharmachakra.fba_android.ui.theme.FbaColors
import com.dharmachakra.fba_android.ui.theme.FbaDimens

/**
 * The Now Playing bar while a transcript is being read aloud: speaker image, title,
 * "Read aloud · device voice", pause or play, and (when paused) a button to stop.
 * Tapping the bar goes back to the text.
 */
@Composable
fun ReadAloudBar(state: ReadAloud.State?, onOpen: () -> Unit, onToggle: () -> Unit, onStop: () -> Unit) {
    AnimatedVisibility(visible = state != null, enter = slideInVertically { it }, exit = slideOutVertically { it }) {
        val s = state ?: return@AnimatedVisibility
        val shape = RoundedCornerShape(12.dp)
        Row(
            modifier = Modifier
                .padding(horizontal = 12.dp, vertical = 6.dp)
                .fillMaxWidth()
                .height(56.dp)
                .clip(shape)
                .background(FbaColors.grey50)
                .border(1.dp, Color.Black.copy(alpha = 0.06f), shape)
                .clickable(onClickLabel = "Open the text", onClick = onOpen)
                .padding(start = 10.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Artwork(url = s.imageUrl, modifier = Modifier.size(40.dp).clip(RoundedCornerShape(FbaDimens.radiusThumb)))
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(s.title, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = FbaColors.black, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text("Read aloud · device voice", fontSize = 13.sp, color = FbaColors.meta, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Box(Modifier.size(FbaDimens.minTouch), contentAlignment = Alignment.Center) {
                IconButton(onClick = onToggle) {
                    Icon(
                        if (s.speaking) Icons.Default.Pause else Icons.Default.PlayArrow,
                        contentDescription = if (s.speaking) "Pause reading aloud" else "Carry on reading aloud",
                        tint = FbaColors.black,
                    )
                }
            }
            if (!s.speaking) {
                Box(Modifier.size(FbaDimens.minTouch), contentAlignment = Alignment.Center) {
                    IconButton(onClick = onStop) { Icon(Icons.Default.Close, contentDescription = "Stop reading aloud", tint = FbaColors.black) }
                }
            }
        }
    }
}
