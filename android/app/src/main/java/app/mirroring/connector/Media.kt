package app.mirroring.connector

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import org.json.JSONObject

/** What's playing on the phone. Use from the main thread, except [snapshot] and [control]. */
class Media(private val context: Context, private val emit: (String, JSONObject) -> Unit) {
    private val manager = context.getSystemService(MediaSessionManager::class.java)
    private val component = ComponentName(context, ConnectorService::class.java)
    private val main = Handler(Looper.getMainLooper())
    private val watched = HashMap<MediaSession.Token, Pair<MediaController, MediaController.Callback>>()
    private val sessionsChanged = MediaSessionManager.OnActiveSessionsChangedListener { watch(it.orEmpty()) }
    private val announce = Runnable { emit("media", snapshot()) }

    fun start() {
        manager.addOnActiveSessionsChangedListener(sessionsChanged, component, main)
        watch(manager.getActiveSessions(component))
    }

    fun stop() {
        manager.removeOnActiveSessionsChangedListener(sessionsChanged)
        watched.values.forEach { (controller, callback) -> controller.unregisterCallback(callback) }
        watched.clear()
        main.removeCallbacks(announce)
    }

    private fun watch(controllers: List<MediaController>) {
        val live = controllers.map { it.sessionToken }.toSet()
        watched.keys.filter { it !in live }.forEach { token ->
            watched.remove(token)?.let { (controller, callback) -> controller.unregisterCallback(callback) }
        }
        for (controller in controllers) {
            if (controller.sessionToken in watched) continue
            val callback = object : MediaController.Callback() {
                override fun onPlaybackStateChanged(state: PlaybackState?) = changed()
                override fun onMetadataChanged(metadata: MediaMetadata?) = changed()
            }
            controller.registerCallback(callback, main)
            watched[controller.sessionToken] = controller to callback
        }
        changed()
    }

    /** A track change arrives as a burst of callbacks, so wait for it to settle. */
    private fun changed() {
        main.removeCallbacks(announce)
        main.postDelayed(announce, 250)
    }

    private fun current(): MediaController? {
        val all = manager.getActiveSessions(component).filter { it.metadata != null }
        return all.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING } ?: all.firstOrNull()
    }

    fun snapshot(): JSONObject {
        val c = current() ?: return JSONObject().put("active", false)
        val m = c.metadata ?: return JSONObject().put("active", false)
        val art = m.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) ?: m.getBitmap(MediaMetadata.METADATA_KEY_ART)
        return JSONObject()
            .put("active", true)
            .put("package", c.packageName)
            .put("title", m.getText(MediaMetadata.METADATA_KEY_TITLE)?.toString().orEmpty())
            .put("artist", m.getText(MediaMetadata.METADATA_KEY_ARTIST)?.toString().orEmpty())
            .put("playing", c.playbackState?.state == PlaybackState.STATE_PLAYING)
            .put("art", art?.let { Images.encode(it, 160, Bitmap.CompressFormat.JPEG) } ?: "")
    }

    fun control(action: String) {
        val c = current() ?: throw CommandError("Nothing is playing")
        val t = c.transportControls
        when (action) {
            "toggle" -> if (c.playbackState?.state == PlaybackState.STATE_PLAYING) t.pause() else t.play()
            "next" -> t.skipToNext()
            "previous" -> t.skipToPrevious()
            else -> throw CommandError("Unknown media action")
        }
    }
}
