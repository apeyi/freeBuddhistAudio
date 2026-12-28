package com.dharmachakra.fba_android.player

import android.view.KeyEvent

/** What a headphone or car button does while a text is read aloud. Pure, unit-tested. */
object ReadAloudKeys {
    enum class Action { PAUSE, RESUME, STOP, NOTHING }

    fun action(keyCode: Int, speaking: Boolean): Action = when (keyCode) {
        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_HEADSETHOOK -> if (speaking) Action.PAUSE else Action.RESUME
        KeyEvent.KEYCODE_MEDIA_PAUSE -> if (speaking) Action.PAUSE else Action.NOTHING
        KeyEvent.KEYCODE_MEDIA_PLAY -> if (speaking) Action.NOTHING else Action.RESUME
        KeyEvent.KEYCODE_MEDIA_STOP -> Action.STOP
        else -> Action.NOTHING // a text has nothing to skip to
    }
}
