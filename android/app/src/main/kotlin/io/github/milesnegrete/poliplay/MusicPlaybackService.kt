package io.github.milesnegrete.poliplay

import android.app.PendingIntent
import android.os.Handler
import android.os.Looper
import androidx.media3.common.Player
import android.content.Intent
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

@OptIn(UnstableApi::class)
class MusicPlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    private val handler = Handler(Looper.getMainLooper())
    private fun save(id: String?, position: Long) {
        if (id == null) return
        val edit = getSharedPreferences("audio", MODE_PRIVATE).edit()
        if (position < 1000) edit.remove(id) else edit.putLong(id, position)
        edit.apply()
    }
    private val checkpoint = object : Runnable {
        override fun run() {
            session?.player?.let {
                if (it.isPlaying) save(it.currentMediaItem?.mediaId, it.currentPosition)
            }
            handler.postDelayed(this, 5000)
        }
    }

    override fun onCreate() {
        super.onCreate()
        val audio = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        val player = ExoPlayer.Builder(this)
            .setAudioAttributes(audio, true)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        // This service only plays audio, including soundtracks from video files.
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true).build()
        player.addListener(object : Player.Listener {
            override fun onPositionDiscontinuity(oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int) {
                if (reason == Player.DISCONTINUITY_REASON_AUTO_TRANSITION ||
                    oldPosition.mediaItem?.mediaId != newPosition.mediaItem?.mediaId) {
                    save(oldPosition.mediaItem?.mediaId, if (reason == Player.DISCONTINUITY_REASON_AUTO_TRANSITION) 0 else oldPosition.positionMs)
                }
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (!isPlaying) save(player.currentMediaItem?.mediaId,
                    if (player.playbackState == Player.STATE_ENDED) 0 else player.currentPosition)
            }
        })
        handler.post(checkpoint)
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        session = MediaSession.Builder(this, player)
            .setSessionActivity(openApp)
            .setCallback(object : MediaSession.Callback {
                override fun onAddMediaItems(
                    session: MediaSession,
                    controller: MediaSession.ControllerInfo,
                    mediaItems: List<MediaItem>,
                ): ListenableFuture<List<MediaItem>> {
                    if (controller.uid != applicationInfo.uid) {
                        return Futures.immediateFailedFuture(SecurityException("Only PoliPlay can select tracks."))
                    }
                    val resolved = mediaItems.map { item ->
                        val uri = item.requestMetadata.mediaUri
                        if (uri?.scheme !in setOf("content", "file")) {
                            return Futures.immediateFailedFuture(IllegalArgumentException("Invalid track URI."))
                        }
                        item.buildUpon().setUri(uri).build()
                    }
                    return Futures.immediateFuture(resolved)
                }
            }).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onDestroy() {
        handler.removeCallbacks(checkpoint)
        session?.let {
            it.player.release()
            it.release()
        }
        session = null
        super.onDestroy()
    }
}
