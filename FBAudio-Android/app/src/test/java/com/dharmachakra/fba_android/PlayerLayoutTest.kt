package com.dharmachakra.fba_android

import com.dharmachakra.fba_android.ui.player.PlayerLayout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PlayerLayoutTest {
    @Test fun usualPhonesAndTabletsKeepTheFullArtwork() {
        assertEquals(PlayerLayout(false, 272f), PlayerLayout.forSize(402f, 781f))
        assertEquals(PlayerLayout(false, 272f), PlayerLayout.forSize(1180f, 780f))
    }

    @Test fun aSmallPhoneGetsASmallerArtwork() {
        assertEquals(PlayerLayout(false, 179f), PlayerLayout.forSize(375f, 647f))
        assertEquals(140f, PlayerLayout.forSize(320f, 520f).artworkHeight, 0f)
    }

    @Test fun aPhoneOnItsSidePutsTheControlsNextToTheArtwork() {
        val layout = PlayerLayout.forSize(667f, 375f)
        assertTrue(layout.sideBySide)
        assertTrue(layout.artworkHeight < 200f)
    }
}
