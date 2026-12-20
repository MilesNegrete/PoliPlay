package com.example.poliplay

import android.content.Context
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import androidx.core.content.ContextCompat
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class AndroidMusic(private val context: Context, private val refresh: () -> Unit) {
    private var connection: ListenableFuture<MediaController>? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method !in setOf("open", "state", "play", "pause", "seek", "stop", "settings", "speed")) {
            result.notImplemented()
            return
        }
        val future = connection ?: MediaController.Builder(
            context, SessionToken(context, ComponentName(context, MusicPlaybackService::class.java)),
        ).buildAsync().also { pending ->
            connection = pending
            pending.addListener({
                if (connection === pending) {
                    runCatching { pending.get() }.getOrNull()?.addListener(object : Player.Listener {
                        override fun onEvents(player: Player, events: Player.Events) {
                            if (events.containsAny(Player.EVENT_IS_PLAYING_CHANGED,
                                    Player.EVENT_PLAYBACK_STATE_CHANGED, Player.EVENT_PLAYER_ERROR,
                                    Player.EVENT_POSITION_DISCONTINUITY)) refresh()
                        }
                    })
                }
            }, ContextCompat.getMainExecutor(context))
        }
        future.addListener({
            try {
                val player = future.get()
                if (call.method == "open" || call.method == "settings") {
                    player.volume = if (call.argument<Boolean>("muted") == true) 0f
                        else call.argument<Number>("volume")?.toFloat()?.coerceIn(0f, 1f) ?: 1f
                    player.repeatMode = if (call.argument<Boolean>("loop") == true)
                        Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
                }
                if (call.method == "open" || call.method == "speed") {
                    player.setPlaybackSpeed(call.argument<Number>("speed")?.toFloat() ?: 1f)
                }
                when (call.method) {
                    "open" -> {
                        val path = requireNotNull(call.argument<String>("path"))
                        val title = requireNotNull(call.argument<String>("title"))
                        if (player.currentMediaItem?.mediaId != path || player.playerError != null) {
                            val uri = if (path.startsWith("content://")) Uri.parse(path) else Uri.fromFile(File(path))
                            player.setMediaItem(MediaItem.Builder()
                                .setMediaId(path)
                                .setMediaMetadata(MediaMetadata.Builder().setTitle(title).build())
                                .setRequestMetadata(MediaItem.RequestMetadata.Builder().setMediaUri(uri).build())
                                .build())
                            player.prepare()
                            player.playWhenReady = call.argument<Boolean>("restore") != true
                        } else if (call.argument<Boolean>("restore") != true) {
                            if (player.playbackState == Player.STATE_ENDED) player.seekToDefaultPosition()
                            player.play()
                        }
                    }
                    "play" -> {
                        if (player.playbackState == Player.STATE_ENDED) player.seekToDefaultPosition()
                        player.play()
                    }
                    "pause" -> player.pause()
                    "seek" -> player.seekTo(requireNotNull(call.argument<Number>("position")).toLong())
                    "stop" -> {
                        player.stop()
                        player.clearMediaItems()
                    }
                }
                result.success(mapOf(
                    "path" to player.currentMediaItem?.mediaId,
                    "ended" to (player.playbackState == Player.STATE_ENDED),
                    "playing" to player.isPlaying,
                    "loading" to (player.playbackState == Player.STATE_BUFFERING),
                    "position" to player.currentPosition,
                    "duration" to player.duration.takeUnless { it == C.TIME_UNSET },
                    "seekable" to player.isCurrentMediaItemSeekable,
                    "error" to player.playerError?.message,
                ))
            } catch (error: Exception) {
                if (future.isCancelled || (future.isDone && runCatching { future.get() }.isFailure)) {
                    if (connection === future) connection = null
                }
                result.error("music_playback", error.cause?.message ?: error.message, null)
            }
        }, ContextCompat.getMainExecutor(context))
    }

    fun close() {
        connection?.let(MediaController::releaseFuture)
        connection = null
    }
}
