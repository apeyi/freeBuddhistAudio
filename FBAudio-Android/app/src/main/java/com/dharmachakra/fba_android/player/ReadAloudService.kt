package com.dharmachakra.fba_android.player

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.dharmachakra.fba_android.R
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import dagger.hilt.android.AndroidEntryPoint
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * Read aloud on the lock screen and in the notifications: title, play or pause, stop.
 * Runs in the foreground while a text is being read. That is also what lets the reading go on
 * with the screen off: from Android 15 an app in the background gets no audio focus otherwise.
 */
@OptIn(UnstableApi::class)
@AndroidEntryPoint
class ReadAloudService : MediaSessionService() {

    @Inject lateinit var readAloud: ReadAloud

    private var session: MediaSession? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onCreate() {
        super.onCreate()
        // Its own notification, next to the talk player's.
        setMediaNotificationProvider(
            DefaultMediaNotificationProvider.Builder(this)
                .setNotificationId(NOTIFICATION_ID)
                .setChannelId("read_aloud")
                .setChannelName(R.string.read_aloud_channel)
                .build()
        )
        val player = ReadAloudPlayer(readAloud)
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            it.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        session = MediaSession.Builder(this, player).setId("read_aloud")
            .apply { if (open != null) setSessionActivity(open) }
            .build()
            .also { addSession(it) }
        scope.launch {
            readAloud.state.collect {
                player.changed()
                if (it == null) stopSelf()
            }
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Like a talk: swiping the app away leaves a text that is being read alone.
        if (readAloud.state.value?.speaking != true) readAloud.stop()
    }

    override fun onDestroy() {
        scope.cancel()
        session?.run {
            player.release()
            release()
        }
        session = null
        super.onDestroy()
    }

    companion object {
        private const val NOTIFICATION_ID = 1002

        fun start(context: Context) {
            // Refused when the app is in the background; the reading itself then carries on as it can.
            runCatching { context.startService(Intent(context, ReadAloudService::class.java)) }
        }
    }
}

/** [ReadAloud] as the media session sees it: one item that plays, pauses and stops. */
@OptIn(UnstableApi::class)
internal class ReadAloudPlayer(private val readAloud: ReadAloud) : SimpleBasePlayer(Looper.getMainLooper()) {

    fun changed() = invalidateState()

    override fun getState(): State {
        val s = readAloud.state.value
        val builder = State.Builder().setAvailableCommands(COMMANDS)
        if (s == null) return builder.setPlaybackState(Player.STATE_IDLE).build()
        val metadata = MediaMetadata.Builder()
            .setTitle(s.title)
            .setArtist("Read aloud")
            .setArtworkUri(s.imageUrl.takeIf { it.isNotBlank() }?.let(Uri::parse))
            .build()
        return builder
            .setPlaylist(listOf(
                MediaItemData.Builder(s.key)
                    .setMediaItem(MediaItem.Builder().setMediaId(s.key).setMediaMetadata(metadata).build())
                    .setMediaMetadata(metadata)
                    .build()
            ))
            .setPlaybackState(Player.STATE_READY)
            .setPlayWhenReady(s.speaking, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
            .build()
    }

    override fun handleSetPlayWhenReady(playWhenReady: Boolean): ListenableFuture<*> {
        if (playWhenReady) readAloud.resume() else readAloud.pause()
        return Futures.immediateVoidFuture()
    }

    override fun handleStop(): ListenableFuture<*> {
        readAloud.stop()
        return Futures.immediateVoidFuture()
    }

    override fun handleRelease(): ListenableFuture<*> = Futures.immediateVoidFuture()

    private companion object {
        val COMMANDS: Player.Commands = Player.Commands.Builder().addAll(
            Player.COMMAND_PLAY_PAUSE, Player.COMMAND_STOP, Player.COMMAND_RELEASE,
            Player.COMMAND_GET_CURRENT_MEDIA_ITEM, Player.COMMAND_GET_METADATA, Player.COMMAND_GET_TIMELINE,
        ).build()
    }
}
