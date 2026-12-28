package com.dharmachakra.fba_android.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Draws a generated tile (SPEC "Tile artwork"): (1) the main colour blending into its partner
 * along the diagonal, (2) a broad glow of the third colour bottom right, (3) the main colour
 * again, lightly, bottom left behind the title, (4) a broad soft white wash placed clear of the
 * icon and title, then one white icon ([TileIcons], decorative) and the title. Mirrors iOS `TileArtwork`.
 */
@Composable
fun TileArtwork(
    colors: TileArt.Colors,
    modifier: Modifier = Modifier,
    icon: TileIconRules.Icon? = null,
    wash: TileArt.Wash = TileArt.WASHES[0],
    title: String? = null,
    caption: String? = null,
    titleWidth: Dp = Dp.Unspecified,
) {
    BoxWithConstraints(modifier.drawBehind { drawTile(colors, wash) }) {
        if (icon != null) {
            val side = maxHeight * TileArt.ICON_HEIGHT * icon.scale
            TileIcon(
                icon,
                Modifier.size(side)
                    .offset(x = maxWidth * icon.centreX - side / 2, y = maxHeight * TileArt.ICON_CENTRE_Y - side / 2),
            )
        }
        if (caption != null) {
            Text(caption, fontSize = 11.sp, color = Color.White, modifier = Modifier.align(Alignment.TopStart).padding(14.dp))
        }
        if (title != null) {
            Text(
                title,
                fontSize = 16.sp,
                lineHeight = 19.sp,
                fontWeight = FontWeight.Medium,
                color = Color.White,
                modifier = Modifier.align(Alignment.BottomStart).padding(start = 14.dp, end = 14.dp, bottom = 12.dp).widthIn(max = titleWidth),
            )
        }
    }
}

/** The white icon alone. Nothing for TalkBack: the tile's title is the label. */
@Composable
private fun TileIcon(icon: TileIconRules.Icon, modifier: Modifier) {
    val assets = LocalContext.current.assets
    val drawing = remember(icon.id) { TileIcons.drawing(assets, icon) } ?: return
    Canvas(modifier) {
        val art = drawing.art
        withTransform({
            scale(size.width / TileIconArt.SIZE, size.height / TileIconArt.SIZE, pivot = Offset.Zero)
            translate(art.translateX, art.translateY)
            scale(art.scale, art.scale, pivot = Offset.Zero)
        }) {
            art.shapes.forEachIndexed { i, s -> drawPath(drawing.paths[i], Color.White, alpha = icon.opacity * s.opacity) }
        }
    }
}

private fun DrawScope.drawTile(c: TileArt.Colors, wash: TileArt.Wash) {
    val main = Color(c.main)
    val partner = Color(c.partner)
    val glow = Color(c.glow)
    drawRect(
        Brush.linearGradient(
            0.143f to main, 0.571f to partner, 0.857f to partner,
            start = Offset.Zero, end = Offset(size.width, size.height),
        ),
    )
    // Elliptical glows: drawn in unit space scaled to the tile, as in the Figma gradients.
    fun glowAt(cx: Float, cy: Float, r: Float, vararg stops: Pair<Float, Color>) {
        withTransform({ scale(size.width, size.height, pivot = Offset.Zero) }) {
            drawRect(Brush.radialGradient(*stops, center = Offset(cx, cy), radius = r), size = Size(1f, 1f))
        }
    }
    glowAt(1f, 0.95f, 0.70f, 0f to glow, 0.35f to glow.copy(alpha = 0.85f), 0.7f to glow.copy(alpha = 0.35f), 1f to Color.Transparent)
    glowAt(0f, 1f, 0.45f, 0f to main.copy(alpha = 0.7f), 0.5f to main.copy(alpha = 0.35f), 1f to Color.Transparent)
    glowAt(wash.x, wash.y, 0.675f,
        0f to Color.White.copy(alpha = 0.85f), 0.3f to Color.White.copy(alpha = 0.765f),
        0.6f to Color.White.copy(alpha = 0.3825f), 1f to Color.Transparent)
}
