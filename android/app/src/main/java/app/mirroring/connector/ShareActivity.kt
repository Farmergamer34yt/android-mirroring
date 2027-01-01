package app.mirroring.connector

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Parcelable
import android.widget.Toast

/** "Send to Mac" in the share sheet. */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uris = uris(intent)
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val app = applicationContext
        // The permission to read the shared files lasts as long as this activity, so finish only after copying.
        Thread {
            val message = try {
                val outbox = Outbox(app)
                val items = when {
                    uris.isNotEmpty() -> uris.map { outbox.addFile(it) }
                    !text.isNullOrBlank() -> listOf(outbox.addText(text))
                    else -> throw CommandError("Nothing to share")
                }
                val now = items.map { ConnectorService.announceShared(it) }.all { it }
                if (now) R.string.shared_now else R.string.shared_later
            } catch (_: Exception) {
                R.string.share_failed
            }
            Handler(Looper.getMainLooper()).post {
                Toast.makeText(app, message, Toast.LENGTH_SHORT).show()
                finish()
            }
        }.start()
    }

    /** Only content links: a file link could be used to make this app leak its own private files. */
    @Suppress("DEPRECATION")
    private fun uris(intent: Intent): List<Uri> {
        val found = if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            intent.getParcelableArrayListExtra<Parcelable>(Intent.EXTRA_STREAM).orEmpty()
        } else {
            listOfNotNull(intent.getParcelableExtra<Parcelable>(Intent.EXTRA_STREAM))
        }
        return found.filterIsInstance<Uri>().filter { it.scheme == "content" }
    }
}
