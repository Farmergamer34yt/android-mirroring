package app.mirroring.connector

import android.app.Notification
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import android.service.notification.NotificationListenerService.Ranking
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

/** Turns notifications into messages for the Mac, and carries out actions on them. */
class Notifications(private val context: Context) {

    fun isRelevant(sbn: StatusBarNotification): Boolean {
        val n = sbn.notification
        if (sbn.packageName == context.packageName || sbn.packageName in SYSTEM_PACKAGES) return false
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return false
        if (n.category == Notification.CATEGORY_TRANSPORT) return false // shown as Now Playing instead
        if (n.extras.containsKey(Notification.EXTRA_MEDIA_SESSION)) return false
        val service = n.flags and Notification.FLAG_FOREGROUND_SERVICE != 0
        return !service || n.category == Notification.CATEGORY_MESSAGE || isLive(n)
    }

    fun toJson(sbn: StatusBarNotification, ranking: Ranking?): JSONObject {
        val n = sbn.notification
        val extras = n.extras
        val messages = messages(extras)
        val conversation = extras.text(Notification.EXTRA_CONVERSATION_TITLE)
        val sender = messages.lastOrNull()?.optString("sender").orEmpty()
        val base = extras.text(Notification.EXTRA_TITLE)
        val title = when {
            conversation.isNotEmpty() && sender.isNotEmpty() && conversation != sender -> "$conversation • $sender"
            conversation.isNotEmpty() -> conversation
            else -> base
        }
        val body = messages.lastOrNull()?.optString("text").orEmpty()
            .ifEmpty { extras.text(Notification.EXTRA_BIG_TEXT) }
            .ifEmpty { extras.text(Notification.EXTRA_TEXT) }
            .ifEmpty { extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.lastOrNull()?.toString().orEmpty() }
            .ifEmpty { extras.text(Notification.EXTRA_SUB_TEXT) }

        val actions = JSONArray()
        n.actions.orEmpty().forEachIndexed { index, action ->
            if (freeFormInput(action) == null && !action.title.isNullOrBlank()) {
                actions.put(JSONObject().put("index", index).put("title", action.title.toString()))
            }
        }
        val isCall = n.category == Notification.CATEGORY_CALL
        return JSONObject()
            .put("key", sbn.key)
            .put("package", sbn.packageName)
            .put("app", appLabel(sbn))
            .put("title", title)
            .put("conversation", conversation.ifEmpty { base })
            .put("text", body)
            .put("time", if (n.`when` > 0) n.`when` else sbn.postTime)
            .put("category", n.category.orEmpty())
            .put("messaging", messages.isNotEmpty() || n.category == Notification.CATEGORY_MESSAGE)
            .put("messages", JSONArray(messages))
            .put("clearable", sbn.isClearable)
            .put("live", isLive(n))
            .put("progress", extras.getInt(Notification.EXTRA_PROGRESS))
            .put("progressMax", extras.getInt(Notification.EXTRA_PROGRESS_MAX))
            .put("silent", ranking != null && (ranking.importance < IMPORTANCE_DEFAULT || !ranking.matchesInterruptionFilter()))
            .put("alertOnce", n.flags and Notification.FLAG_ONLY_ALERT_ONCE != 0)
            .put("canReply", replyAction(n) != null)
            .put("actions", actions)
            .put("ringing", isCall && (extras.containsKey(ANSWER) || n.fullScreenIntent != null))
    }

    fun reply(sbn: StatusBarNotification, text: String) {
        val action = replyAction(sbn.notification) ?: throw CommandError("This notification can't be replied to")
        val inputs = action.remoteInputs
        val input = freeFormInput(action)!!
        val intent = Intent().addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
        RemoteInput.addResultsToIntent(inputs, intent, Bundle().apply { putCharSequence(input.resultKey, text) })
        if (Build.VERSION.SDK_INT >= 28) RemoteInput.setResultsSource(intent, RemoteInput.SOURCE_FREE_FORM_INPUT)
        fire(action.actionIntent, intent)
    }

    fun runAction(sbn: StatusBarNotification, index: Int) {
        val action = sbn.notification.actions?.getOrNull(index) ?: throw CommandError("That action is no longer available")
        fire(action.actionIntent, null)
    }

    /** Answer or decline for apps such as WhatsApp. Returns false when the notification offers no such button. */
    fun answerCall(sbn: StatusBarNotification, accept: Boolean): Boolean {
        val extras = sbn.notification.extras
        val intent = extras.parcel<PendingIntent>(if (accept) ANSWER else DECLINE)
            ?: (if (accept) null else extras.parcel<PendingIntent>(HANG_UP))
            ?: return false
        fire(intent, null)
        return true
    }

    private fun fire(pending: PendingIntent?, fill: Intent?) {
        try {
            (pending ?: throw CommandError("That action is no longer available")).send(context, 0, fill)
        } catch (_: PendingIntent.CanceledException) {
            throw CommandError("That action is no longer available")
        }
    }

    private fun replyAction(n: Notification) = n.actions?.firstOrNull { freeFormInput(it) != null }

    private fun freeFormInput(action: Notification.Action): RemoteInput? =
        action.remoteInputs?.firstOrNull { it.allowFreeFormInput }

    /** Things in progress, such as directions, deliveries and timers. */
    private fun isLive(n: Notification): Boolean {
        if (n.flags and Notification.FLAG_ONGOING_EVENT == 0) return false
        return n.category in LIVE_CATEGORIES || n.extras.getInt(Notification.EXTRA_PROGRESS_MAX) > 0 ||
            n.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER)
    }

    private fun messages(extras: Bundle): List<JSONObject> {
        if (Build.VERSION.SDK_INT < 28) return emptyList()
        @Suppress("DEPRECATION")
        val raw: Array<Parcelable> = extras.getParcelableArray(Notification.EXTRA_MESSAGES) ?: return emptyList()
        return Notification.MessagingStyle.Message.getMessagesFromBundleArray(raw).takeLast(12).map {
            JSONObject()
                .put("sender", it.senderPerson?.name?.toString().orEmpty())
                .put("mine", it.senderPerson == null)
                .put("text", it.text?.toString().orEmpty().ifEmpty { if (it.dataUri != null) "Photo" else "" })
                .put("time", it.timestamp)
        }
    }

    private fun appLabel(sbn: StatusBarNotification): String {
        val pm = context.packageManager
        val info = appInfo(sbn) ?: return sbn.packageName.substringAfterLast('.')
        return pm.getApplicationLabel(info).toString()
    }

    /** Apps without a launcher icon are hidden from us, but their notifications carry their ApplicationInfo. */
    fun appInfo(sbn: StatusBarNotification): ApplicationInfo? = try {
        context.packageManager.getApplicationInfo(sbn.packageName, 0)
    } catch (_: Exception) {
        sbn.notification.extras.parcel("android.appInfo")
    }

    private fun Bundle.text(key: String) = getCharSequence(key)?.toString()?.trim().orEmpty()

    @Suppress("DEPRECATION")
    private inline fun <reified T : Parcelable> Bundle.parcel(key: String): T? = getParcelable<Parcelable>(key) as? T

    private companion object {
        const val IMPORTANCE_DEFAULT = 3
        const val ANSWER = "android.answerIntent"
        const val DECLINE = "android.declineIntent"
        const val HANG_UP = "android.hangUpIntent"
        val SYSTEM_PACKAGES = setOf("android", "com.android.systemui")
        val LIVE_CATEGORIES = setOf(
            Notification.CATEGORY_NAVIGATION, Notification.CATEGORY_CALL, Notification.CATEGORY_PROGRESS,
            "stopwatch", "workout", "location_sharing",
        )
    }
}
