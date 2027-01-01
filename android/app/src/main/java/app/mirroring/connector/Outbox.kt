package app.mirroring.connector

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * Items shared to the Mac. They wait here until the Mac has copied them, so sharing works while it's away.
 *
 * Files sit in the app's external folder because adb can read it. The Mac pulls them directly, which is much
 * faster than sending them through the message connection.
 */
class Outbox(private val context: Context) {
    private val root: File?
        get() = context.getExternalFilesDir("outbox")

    fun addText(text: String): JSONObject = save(JSONObject().put("kind", "text").put("text", text.take(MAX_TEXT)))

    fun addFile(uri: Uri): JSONObject {
        val id = UUID.randomUUID().toString()
        val name = displayName(uri).replace(Regex("[/\\\\\\p{Cntrl}]"), "_").trimStart('.').take(150).ifEmpty { "file" }
        val folder = File(root ?: throw CommandError("Storage isn't available"), id)
        folder.mkdirs()
        val file = File(folder, name)
        try {
            val input = context.contentResolver.openInputStream(uri) ?: throw CommandError("Couldn't open the file")
            input.use { source -> file.outputStream().use { source.copyTo(it) } }
        } catch (e: Exception) {
            folder.deleteRecursively()
            throw e
        }
        val path = "/sdcard/Android/data/${context.packageName}/files/outbox/$id/$name"
        return save(JSONObject().put("kind", "file").put("name", name).put("path", path).put("size", file.length()), id)
    }

    fun list(): JSONObject {
        val items = root?.listFiles { f -> f.extension == "json" }.orEmpty().sortedBy { it.lastModified() }
            .mapNotNull { runCatching { JSONObject(it.readText()) }.getOrNull() }
        return JSONObject().put("items", JSONArray(items))
    }

    fun remove(id: String) {
        // The id comes from the Mac, so accept only what this class generates.
        val safe = runCatching { UUID.fromString(id).toString() }.getOrNull() ?: throw CommandError("Unknown item")
        File(root ?: return, "$safe.json").delete()
        File(root ?: return, safe).deleteRecursively()
    }

    private fun save(item: JSONObject, id: String = UUID.randomUUID().toString()): JSONObject {
        item.put("id", id)
        File(root ?: throw CommandError("Storage isn't available"), "$id.json").writeText(item.toString())
        return item
    }

    private fun displayName(uri: Uri): String {
        val name = runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        }.getOrNull()
        return name ?: uri.lastPathSegment ?: "file"
    }

    private companion object { const val MAX_TEXT = 100_000 }
}
