package io.github.milesnegrete.poliplay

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
        if (call.method !in setOf("playlist", "bookmark", "open", "state", "play", "pause", "seek", "stop", "settings", "speed")) {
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
                                    Player.EVENT_MEDIA_ITEM_TRANSITION, Player.EVENT_POSITION_DISCONTINUITY)) refresh()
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
                        Player.REPEAT_MODE_ONE else if (call.argument<Boolean>("repeatAll") == true)
                        Player.REPEAT_MODE_ALL else Player.REPEAT_MODE_OFF
                }
                if (call.method == "open" || call.method == "speed") {
                    player.setPlaybackSpeed(call.argument<Number>("speed")?.toFloat() ?: 1f)
                }
                when (call.method) {
                    "bookmark" -> {
                        val path = requireNotNull(call.argument<String>("path"))
                        result.success(if (player.currentMediaItem?.mediaId == path)
                            (if (player.playbackState == Player.STATE_ENDED) 0L else player.currentPosition)
                            else context.getSharedPreferences("audio", Context.MODE_PRIVATE).getLong(path, 0L))
                        return@addListener
                    }
                    "open", "playlist" -> {
                        val update = call.method == "playlist"
                        val current = player.currentMediaItem?.mediaId
                        val requested = call.argument<String>("path") ?: current
                        val paths = call.argument<List<String>>("paths").orEmpty()
                        val titles = call.argument<List<String>>("titles").orEmpty()
                        val restore = call.argument<Boolean>("restore") == true
                        val path = if (restore && current != null && current in paths) current else requested
                        if (path != null && (!update || path in paths)) {
                            val order = if (path in paths) paths else listOf(path)
                            val same = current == path && player.playerError == null
                            val matches = same && player.mediaItemCount == order.size &&
                                order.indices.all { player.getMediaItemAt(it).mediaId == order[it] }
                            if (!matches) {
                                val items = order.mapIndexed { i, id ->
                                    val uri = if (id.startsWith("content://")) Uri.parse(id) else Uri.fromFile(File(id))
                                    MediaItem.Builder().setMediaId(id)
                                        .setMediaMetadata(MediaMetadata.Builder().setTitle(titles.getOrNull(i) ?: call.argument<String>("title")).build())
                                        .setRequestMetadata(MediaItem.RequestMetadata.Builder().setMediaUri(uri).build()).build()
                                }
                                val offset = call.argument<Number>("offset")?.toLong() ?: if (same) player.currentPosition else if (restore && paths.isNotEmpty())
                                    context.getSharedPreferences("audio", Context.MODE_PRIVATE).getLong(path, 0L) else 0L
                                val play = if (same && (restore || update)) player.playWhenReady else !restore && !update
                                player.setMediaItems(items, order.indexOf(path), offset)
                                player.prepare()
                                player.playWhenReady = play
                            } else if (!restore && !update) {
                                val offset = call.argument<Number>("offset")
                                if (offset != null) player.seekTo(offset.toLong()) else if (player.playbackState == Player.STATE_ENDED) player.seekToDefaultPosition()
                                player.play()
                            }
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
