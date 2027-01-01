package app.mirroring.connector

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** Shows whether a Mac is connected and which permissions are on. */
class MainActivity : Activity() {
    private lateinit var content: LinearLayout
    private val handler = Handler(Looper.getMainLooper())
    private var shown = ""
    private val refresh = object : Runnable {
        override fun run() {
            render()
            handler.postDelayed(this, 1500)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val scroll = ScrollView(this).apply {
            isFillViewport = true
            clipToPadding = false
            addView(content)
        }
        scroll.setOnApplyWindowInsetsListener { v, insets ->
            val side = dp(20)
            if (Build.VERSION.SDK_INT >= 30) {
                val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                v.setPadding(side + bars.left, dp(28) + bars.top, side + bars.right, dp(24) + bars.bottom)
            } else {
                @Suppress("DEPRECATION")
                v.setPadding(side, dp(28) + insets.systemWindowInsetTop, side, dp(24) + insets.systemWindowInsetBottom)
            }
            insets
        }
        setContentView(scroll)
    }

    override fun onResume() {
        super.onResume()
        shown = ""
        refresh.run()
    }

    override fun onPause() {
        handler.removeCallbacks(refresh)
        super.onPause()
    }

    private fun render() {
        val listening = listenerEnabled()
        val connected = listening && ConnectorService.connected > 0
        val developer = Settings.Global.getInt(contentResolver, Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1
        val state = "$listening $connected $developer " + (MESSAGES + CONTACTS + CALLS).map { granted(it) }
        if (state == shown) return // rebuilding would move accessibility focus
        shown = state

        content.removeAllViews()
        val (title, detail) = when {
            !listening -> R.string.status_setup to R.string.status_setup_detail
            connected -> R.string.status_connected to R.string.status_connected_detail
            else -> R.string.status_waiting to R.string.status_waiting_detail
        }
        content.addView(text(getString(title), 26f, R.color.text, bold = true).apply {
            if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        })
        content.addView(text(getString(detail), 16f, R.color.text_secondary), margins(top = 6, bottom = 20))

        step(R.string.step_notifications, R.string.step_notifications_detail, listening) { openListenerSettings() }
        if (packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)) {
            step(R.string.step_messages, R.string.step_messages_detail, allGranted(MESSAGES)) { ask(MESSAGES) }
        }
        step(R.string.step_contacts, R.string.step_contacts_detail, allGranted(CONTACTS)) { ask(CONTACTS) }
        if (packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)) {
            step(R.string.step_calls, R.string.step_calls_detail, allGranted(CALLS)) { ask(CALLS) }
        }
        val wireless = if (developer) R.string.step_wireless_detail else R.string.step_wireless_locked
        step(R.string.step_wireless, wireless, false, R.string.open) {
            open(Intent(if (developer) Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS else Settings.ACTION_DEVICE_INFO_SETTINGS))
        }
        content.addView(text(getString(R.string.privacy), 14f, R.color.text_secondary), margins(top = 12, bottom = 0))
    }

    private fun step(title: Int, detail: Int, done: Boolean, button: Int = R.string.allow, action: () -> Unit) {
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(16), dp(18), dp(16))
            background = GradientDrawable().apply { setColor(getColor(R.color.card)); cornerRadius = dp(14).toFloat() }
        }
        val header = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        header.addView(text(getString(title), 17f, R.color.text, bold = true), LinearLayout.LayoutParams(0, -2, 1f))
        if (done) header.addView(text(getString(R.string.allowed), 15f, R.color.ok, bold = true))
        card.addView(header)
        card.addView(text(getString(detail), 15f, R.color.text_secondary), margins(top = 4, bottom = 0))
        if (!done) {
            card.addView(Button(this).apply {
                setText(button)
                isAllCaps = false
                textSize = 16f
                minHeight = dp(48)
                setTextColor(getColor(R.color.on_accent))
                contentDescription = "${getString(button)}: ${getString(title)}"
                background = GradientDrawable().apply { setColor(getColor(R.color.accent)); cornerRadius = dp(10).toFloat() }
                setPadding(dp(20), 0, dp(20), 0)
                setOnClickListener { action() }
            }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(12) })
        }
        content.addView(card, margins(top = 0, bottom = 12))
    }

    private fun text(value: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = value
        textSize = size
        setTextColor(getColor(color))
        setLineSpacing(0f, 1.15f)
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    private fun margins(top: Int, bottom: Int) =
        LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(top); bottomMargin = dp(bottom) }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun listenerEnabled(): Boolean {
        val mine = ComponentName(this, ConnectorService::class.java)
        return Settings.Secure.getString(contentResolver, "enabled_notification_listeners").orEmpty()
            .split(':').any { ComponentName.unflattenFromString(it) == mine }
    }

    private fun openListenerSettings() {
        val detail = if (Build.VERSION.SDK_INT >= 30) {
            Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                ComponentName(this, ConnectorService::class.java).flattenToString(),
            )
        } else null
        if (detail == null || !open(detail)) open(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
    }

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
    private fun allGranted(list: List<String>) = list.all { granted(it) }

    private fun ask(list: List<String>) {
        val prefs = getPreferences(MODE_PRIVATE)
        val asked = prefs.getBoolean(list[0], false)
        // After a second refusal Android stops showing the prompt, so go to the app's settings instead.
        if (asked && list.none { shouldShowRequestPermissionRationale(it) }) {
            open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
            return
        }
        prefs.edit().putBoolean(list[0], true).apply()
        requestPermissions(list.toTypedArray(), 1)
    }

    private fun open(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: Exception) {
        false
    }

    private companion object {
        val MESSAGES = listOf(Manifest.permission.READ_SMS, Manifest.permission.SEND_SMS)
        val CONTACTS = listOf(Manifest.permission.READ_CONTACTS)
        val CALLS = listOf(Manifest.permission.ANSWER_PHONE_CALLS)
    }
}
