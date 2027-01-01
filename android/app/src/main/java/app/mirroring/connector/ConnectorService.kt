package app.mirroring.connector

import android.Manifest
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.telecom.TelecomManager
import org.json.JSONArray
import org.json.JSONObject

/** Runs for as long as notification access is on, and answers the Mac. */
class ConnectorService : NotificationListenerService() {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var notifications: Notifications
    private lateinit var sms: Sms
    private lateinit var media: Media
    private lateinit var ringer: Ringer
    private lateinit var outbox: Outbox
    private var server: ConnectorServer? = null
    private var observing = false
    private var lastBattery = ""

    private val messagesChanged = Runnable { emit("sms_changed", JSONObject()) }
    private val messageObserver = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            main.removeCallbacks(messagesChanged)
            main.postDelayed(messagesChanged, 400)
        }
    }
    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val now = battery(intent)
            if (now.toString() != lastBattery) {
                lastBattery = now.toString()
                emit("battery", now)
            }
        }
    }

    override fun onListenerConnected() {
        if (server != null) return
        notifications = Notifications(this)
        sms = Sms(this, ::emit).also { it.register() }
        media = Media(this, ::emit)
        ringer = Ringer(this)
        outbox = Outbox(this)
        registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        server = ConnectorServer(::handle) { count ->
            connected = count
            if (count > 0) main.post { observeMessages() }
        }.also { it.start() }
        instance = this
        runCatching { media.start() }
    }

    override fun onListenerDisconnected() = shutDown()

    override fun onDestroy() {
        shutDown()
        super.onDestroy()
    }

    private fun shutDown() {
        val s = server ?: return
        server = null
        instance = null
        connected = 0
        s.stop()
        ringer.stop()
        runCatching { media.stop() }
        runCatching { sms.unregister() }
        runCatching { unregisterReceiver(batteryReceiver) }
        if (observing) contentResolver.unregisterContentObserver(messageObserver)
        observing = false
        main.removeCallbacks(messagesChanged)
    }

    /** The SMS permission may be granted after the service started, so this is tried at each connection. */
    private fun observeMessages() {
        if (observing || server == null || !granted(Manifest.permission.READ_SMS)) return
        observing = runCatching {
            contentResolver.registerContentObserver(Uri.parse("content://mms-sms/"), true, messageObserver)
        }.isSuccess
    }

    private fun emit(event: String, data: JSONObject) { server?.broadcast(event, data) }

    override fun onNotificationPosted(sbn: StatusBarNotification, rankingMap: RankingMap?) {
        val s = server ?: return
        if (s.connectedCount == 0 || !notifications.isRelevant(sbn)) return
        emit("notification", notifications.toJson(sbn, ranking(sbn.key, rankingMap)))
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        emit("notification_removed", JSONObject().put("key", sbn.key))
    }

    private fun ranking(key: String, map: RankingMap?): Ranking? {
        val r = Ranking()
        return if ((map ?: currentRanking)?.getRanking(key, r) == true) r else null
    }

    private fun find(args: JSONObject): StatusBarNotification =
        getActiveNotifications(arrayOf(args.getString("key")))?.firstOrNull()
            ?: throw CommandError("That notification is gone")

    /** Runs on a worker thread. */
    private fun handle(cmd: String, args: JSONObject): JSONObject {
        val done = JSONObject()
        when (cmd) {
            "hello" -> return hello()
            "notifications" -> {
                val list = activeNotifications.orEmpty().filter { notifications.isRelevant(it) }
                    .map { notifications.toJson(it, ranking(it.key, null)) }
                return done.put("notifications", JSONArray(list))
            }
            "notification.dismiss" -> cancelNotification(args.getString("key"))
            "notification.reply" -> notifications.reply(find(args), args.getString("text"))
            "notification.action" -> notifications.runAction(find(args), args.getInt("index"))
            "call.answer" -> answer(args, true)
            "call.decline" -> answer(args, false)
            "sms.list" -> return sms.list(args.optLong("since"), args.optInt("limit", 1000).coerceIn(1, 5000))
            "sms.send" -> sms.send(args.getString("to"), args.getString("text"), args.getString("token"))
            "sms.image" -> return sms.image(args.getString("part"))
            "contacts" -> return sms.contacts()
            "apps" -> return apps()
            "icon" -> return icon(args.getString("package"))
            "media" -> return media.snapshot()
            "media.control" -> media.control(args.getString("action"))
            "ring.start" -> ringer.start()
            "ring.stop" -> ringer.stop()
            "clipboard.set" -> main.post {
                getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Mac", args.optString("text")))
            }
            "outbox" -> return outbox.list()
            "outbox.done" -> outbox.remove(args.getString("item"))
            else -> throw CommandError("Unknown command: $cmd")
        }
        return done
    }

    private fun hello(): JSONObject {
        val sticky = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val permissions = JSONObject()
            .put("readSms", granted(Manifest.permission.READ_SMS))
            .put("sendSms", granted(Manifest.permission.SEND_SMS))
            .put("contacts", granted(Manifest.permission.READ_CONTACTS))
            .put("calls", granted(Manifest.permission.ANSWER_PHONE_CALLS))
        return JSONObject()
            .put("protocol", 1)
            .put("version", packageManager.getPackageInfo(packageName, 0).versionName)
            .put("model", Build.MODEL)
            .put("sdk", Build.VERSION.SDK_INT)
            .put("permissions", permissions)
            .put("battery", sticky?.let { battery(it) } ?: JSONObject())
    }

    private fun battery(i: Intent): JSONObject {
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, 0)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1)
        val status = i.getIntExtra(BatteryManager.EXTRA_STATUS, 0)
        return JSONObject().put("percent", level * 100 / scale)
            .put("charging", status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL)
    }

    /** Phone calls go through the phone system. Other apps' calls use their notification's own buttons. */
    @Suppress("DEPRECATION")
    private fun answer(args: JSONObject, accept: Boolean) {
        val sbn = find(args)
        val telecom = getSystemService(TelecomManager::class.java)
        if (sbn.packageName == telecom?.defaultDialerPackage && granted(Manifest.permission.ANSWER_PHONE_CALLS)) {
            if (accept) { telecom.acceptRingingCall(); return }
            if (Build.VERSION.SDK_INT >= 28 && telecom.endCall()) return
        }
        if (!notifications.answerCall(sbn, accept)) throw CommandError("Use the phone to handle this call")
    }

    private fun apps(): JSONObject {
        val pm = packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val list = pm.queryIntentActivities(intent, 0).distinctBy { it.activityInfo.packageName }
            .filter { it.activityInfo.packageName != packageName }
            .map { JSONObject().put("package", it.activityInfo.packageName).put("name", it.loadLabel(pm).toString()) }
        return JSONObject().put("apps", JSONArray(list))
    }

    private fun icon(name: String): JSONObject {
        val drawable = try {
            packageManager.getApplicationIcon(name)
        } catch (_: PackageManager.NameNotFoundException) {
            val sbn = activeNotifications.orEmpty().firstOrNull { it.packageName == name }
            sbn?.let { notifications.appInfo(it) }?.loadIcon(packageManager) ?: throw CommandError("No icon")
        }
        return JSONObject().put("png", Images.encode(drawable, 128))
    }

    private fun granted(permission: String) = checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    companion object {
        /** Number of Macs connected now. */
        @Volatile var connected = 0
            private set
        @Volatile private var instance: ConnectorService? = null

        /** Returns whether a Mac is connected to receive it now. */
        fun announceShared(item: JSONObject): Boolean {
            val service = instance ?: return false
            service.emit("shared", item)
            return connected > 0
        }
    }
}
