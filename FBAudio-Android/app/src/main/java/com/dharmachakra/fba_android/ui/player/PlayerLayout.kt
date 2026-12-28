package com.dharmachakra.fba_android.ui.player

/**
 * Where the full-screen player puts its parts (pure, unit-tested): play and pause must be in
 * view without scrolling, on a small phone and with the phone on its side. Sizes in dp.
 * Mirrors iOS `PlayerLayout`.
 */
data class PlayerLayout(
    /** Artwork and title on the left, the controls on the right. */
    val sideBySide: Boolean,
    val artworkHeight: Float,
) {
    companion object {
        private const val FULL_ARTWORK = 272f
        /** The height at which everything down to the play button fits under the full artwork. */
        private const val FULL_HEIGHT = 740f

        fun forSize(width: Float, height: Float): PlayerLayout {
            if (width > height && height < 500f) return PlayerLayout(true, (height * 0.42f).coerceIn(110f, 200f))
            val missing = (FULL_HEIGHT - height).coerceAtLeast(0f)
            return PlayerLayout(false, (FULL_ARTWORK - missing).coerceAtLeast(140f))
        }
    }
}
