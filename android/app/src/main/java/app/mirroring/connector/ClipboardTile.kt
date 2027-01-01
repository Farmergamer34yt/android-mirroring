package app.mirroring.connector

import android.annotation.SuppressLint
import android.app.Activity
import android.app.PendingIntent
import android.content.ClipboardManager
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.widget.Toast

/** "Send Clipboard to Mac" in Quick Settings. */
class ClipboardTile : TileService() {
    override fun onStartListening() {
        qsTile?.apply {
            state = if (ConnectorService.connected > 0) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
            updateTile()
        }
    }

    /** Nothing is sent from a locked phone: the clipboard can hold private text. */
    override fun onClick() {
        if (isLocked) unlockAndRun(::open) else open()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun open() {
        val intent = Intent(this, ClipboardActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE))
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}

/** Android lets an app read the clipboard only while it has the focus, so the tile opens this invisible screen. */
class ClipboardActivity : Activity() {
    private var started = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || started) return
        started = true
        val item = getSystemService(ClipboardManager::class.java).primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)
        val app = applicationContext
        Thread {
            val message = try {
                val outbox = Outbox(app)
                val uri = item?.uri?.takeIf { it.scheme == "content" }
                val text = item?.coerceToText(app)?.toString()
                val shared = when {
                    uri != null -> outbox.addFile(uri)
                    !text.isNullOrBlank() -> outbox.addText(text)
                    else -> null
                }
                when {
                    shared == null -> R.string.clipboard_empty
                    ConnectorService.announceShared(shared) -> R.string.shared_now
                    else -> R.string.shared_later
                }
            } catch (_: Exception) {
                R.string.share_failed
            }
            Handler(Looper.getMainLooper()).post {
                Toast.makeText(app, message, Toast.LENGTH_SHORT).show()
                finish()
            }
        }.start()
    }
}
