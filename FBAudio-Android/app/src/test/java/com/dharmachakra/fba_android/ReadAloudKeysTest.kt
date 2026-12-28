package com.dharmachakra.fba_android

import android.view.KeyEvent
import com.dharmachakra.fba_android.player.ReadAloudKeys
import com.dharmachakra.fba_android.player.ReadAloudKeys.Action
import org.junit.Assert.assertEquals
import org.junit.Test

class ReadAloudKeysTest {
    @Test
    fun `one button pauses and carries on`() {
        for (key in listOf(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_HEADSETHOOK)) {
            assertEquals(Action.PAUSE, ReadAloudKeys.action(key, speaking = true))
            assertEquals(Action.RESUME, ReadAloudKeys.action(key, speaking = false))
        }
    }

    @Test
    fun `play never pauses and pause never plays`() {
        assertEquals(Action.NOTHING, ReadAloudKeys.action(KeyEvent.KEYCODE_MEDIA_PLAY, speaking = true))
        assertEquals(Action.RESUME, ReadAloudKeys.action(KeyEvent.KEYCODE_MEDIA_PLAY, speaking = false))
        assertEquals(Action.NOTHING, ReadAloudKeys.action(KeyEvent.KEYCODE_MEDIA_PAUSE, speaking = false))
        assertEquals(Action.PAUSE, ReadAloudKeys.action(KeyEvent.KEYCODE_MEDIA_PAUSE, speaking = true))
    }

    @Test
    fun `skipping does nothing and stop stops`() {
        assertEquals(Action.NOTHING, ReadAloudKeys.action(KeyEvent.KEYCODE_MEDIA_NEXT, speaking = true))
        assertEquals(Action.STOP, ReadAloudKeys.action(KeyEvent.KEYCODE_MEDIA_STOP, speaking = true))
    }
}
