package app.mirroring.connector

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract
import android.provider.Telephony
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap

/** Text messages and contacts. */
class Sms(private val context: Context, private val emit: (String, JSONObject) -> Unit) {
    private val resolver get() = context.contentResolver
    /** Message token to the number of parts that the network hasn't accepted yet. */
    private val sending = ConcurrentHashMap<String, Int>()

    private val sentReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            val token = intent.data?.lastPathSegment ?: return
            val left = sending[token] ?: return
            if (resultCode != android.app.Activity.RESULT_OK) {
                sending.remove(token)
                emit("sms_status", JSONObject().put("token", token).put("state", "failed").put("error", reason(resultCode)))
            } else if (left <= 1) {
                sending.remove(token)
                emit("sms_status", JSONObject().put("token", token).put("state", "sent"))
            } else {
                sending[token] = left - 1
            }
        }
    }

    fun register() {
        val filter = IntentFilter(ACTION_SENT).apply { addDataScheme(SCHEME) }
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(sentReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            context.registerReceiver(sentReceiver, filter)
        }
    }

    fun unregister() = context.unregisterReceiver(sentReceiver)

    fun send(to: String, text: String, token: String) {
        if (to.isBlank() || text.isBlank()) throw CommandError("Missing number or message")
        if (token.isBlank()) throw CommandError("Missing token")
        val manager = manager()
        val parts = manager.divideMessage(text)
        sending[token] = parts.size
        val sent = ArrayList<PendingIntent>()
        for (i in parts.indices) {
            val intent = Intent(ACTION_SENT, Uri.parse("$SCHEME://sent/$i/${Uri.encode(token)}")).setPackage(context.packageName)
            sent += PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
        }
        try {
            manager.sendMultipartTextMessage(to, null, parts, sent, null)
        } catch (e: Exception) {
            sending.remove(token)
            throw e
        }
    }

    private fun manager(): SmsManager {
        val sub = SubscriptionManager.getDefaultSmsSubscriptionId()
        val valid = sub != SubscriptionManager.INVALID_SUBSCRIPTION_ID
        if (Build.VERSION.SDK_INT >= 31) {
            val m = context.getSystemService(SmsManager::class.java)
                ?: throw CommandError("This phone can't send text messages")
            return if (valid) m.createForSubscriptionId(sub) else m
        }
        @Suppress("DEPRECATION")
        return if (valid) SmsManager.getSmsManagerForSubscriptionId(sub) else SmsManager.getDefault()
    }

    /** Messages newer than [since] (milliseconds), newest first, and the people in each conversation. */
    fun list(since: Long, limit: Int): JSONObject {
        val messages = JSONArray()
        resolver.query(
            Telephony.Sms.CONTENT_URI, arrayOf("_id", "thread_id", "address", "date", "type", "read", "body"),
            "date > ?", arrayOf(since.toString()), "date DESC",
        )?.use { c ->
            while (c.moveToNext() && messages.length() < limit) {
                if (c.getInt(4) == Telephony.Sms.MESSAGE_TYPE_DRAFT) continue
                messages.put(
                    JSONObject().put("id", "sms-${c.getLong(0)}").put("thread", c.getLong(1))
                        .put("address", c.str(2)).put("date", c.getLong(3)).put("type", c.getInt(4))
                        .put("read", c.getInt(5) == 1).put("body", c.str(6)),
                )
            }
        }
        var mms = 0
        resolver.query(
            Telephony.Mms.CONTENT_URI, arrayOf("_id", "thread_id", "date", "msg_box", "read"),
            "date > ?", arrayOf((since / 1000).toString()), "date DESC",
        )?.use { c ->
            while (c.moveToNext() && mms < MAX_MMS) {
                if (c.getInt(3) == Telephony.Mms.MESSAGE_BOX_DRAFTS) continue
                val id = c.getLong(0)
                val entry = JSONObject().put("id", "mms-$id").put("thread", c.getLong(1)).put("date", c.getLong(2) * 1000)
                    .put("type", c.getInt(3)).put("read", c.getInt(4) == 1).put("address", mmsSender(id))
                if (addParts(id, entry)) { messages.put(entry); mms++ }
            }
        }
        return JSONObject().put("messages", messages).put("threads", threads())
    }

    private fun addParts(id: Long, entry: JSONObject): Boolean {
        val text = StringBuilder()
        var image = -1L
        resolver.query(Uri.parse("content://mms/part"), arrayOf("_id", "ct", "text"), "mid = ?", arrayOf(id.toString()), null)
            ?.use { c ->
                while (c.moveToNext()) {
                    val type = c.str(1)
                    if (type == "text/plain") text.append(c.str(2))
                    else if (type.startsWith("image/") && image < 0) image = c.getLong(0)
                }
            }
        entry.put("body", text.toString())
        if (image >= 0) entry.put("image", image.toString())
        return text.isNotEmpty() || image >= 0
    }

    private fun mmsSender(id: Long): String =
        resolver.query(Uri.parse("content://mms/$id/addr"), arrayOf("address"), "type = 137", null, null)
            ?.use { if (it.moveToFirst()) it.str(0) else "" }?.takeIf { it != "insert-address-token" }.orEmpty()

    private fun threads(): JSONArray {
        val addresses = HashMap<String, String>()
        resolver.query(Uri.parse("content://mms-sms/canonical-addresses"), arrayOf("_id", "address"), null, null, null)
            ?.use { while (it.moveToNext()) addresses[it.str(0)] = it.str(1) }
        val out = JSONArray()
        resolver.query(
            Uri.parse("content://mms-sms/conversations?simple=true"), arrayOf("_id", "recipient_ids"), null, null, "date DESC",
        )?.use { c ->
            while (c.moveToNext() && out.length() < MAX_THREADS) {
                val people = c.str(1).split(' ').mapNotNull { addresses[it] }
                out.put(JSONObject().put("id", c.getLong(0)).put("recipients", JSONArray(people)))
            }
        }
        return out
    }

    fun image(partId: String): JSONObject {
        val id = partId.toLongOrNull() ?: throw CommandError("Bad attachment")
        val uri = ContentUris.withAppendedId(Uri.parse("content://mms/part"), id)
        val bytes = resolver.openInputStream(uri)?.use { it.readBytes() } ?: throw CommandError("Attachment not found")
        if (bytes.size > MAX_IMAGE) throw CommandError("That picture is too large to show")
        return JSONObject().put("image", Base64.encodeToString(bytes, Base64.NO_WRAP))
    }

    fun contacts(): JSONObject {
        val out = JSONArray()
        resolver.query(
            ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
            arrayOf(
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                ContactsContract.CommonDataKinds.Phone.NUMBER,
                ContactsContract.CommonDataKinds.Phone.NORMALIZED_NUMBER,
            ), null, null, null,
        )?.use { c ->
            while (c.moveToNext()) {
                if (c.str(0).isEmpty()) continue
                out.put(JSONObject().put("name", c.str(0)).put("number", c.str(2).ifEmpty { c.str(1) }))
            }
        }
        return JSONObject().put("contacts", out)
    }

    private fun Cursor.str(i: Int) = getString(i).orEmpty()

    private fun reason(code: Int) = when (code) {
        SmsManager.RESULT_ERROR_NO_SERVICE -> "No mobile service"
        SmsManager.RESULT_ERROR_RADIO_OFF -> "Aeroplane mode is on"
        else -> "The network didn't accept the message ($code)"
    }

    private companion object {
        const val ACTION_SENT = "app.mirroring.connector.SMS_SENT"
        const val SCHEME = "mirroring"
        const val MAX_MMS = 120
        const val MAX_THREADS = 400
        const val MAX_IMAGE = 12 shl 20
    }
}
