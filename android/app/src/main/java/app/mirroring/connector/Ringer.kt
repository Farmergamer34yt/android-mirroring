package app.mirroring.connector

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator

/** Makes a misplaced phone ring at full volume, even on silent, for up to 30 seconds. */
class Ringer(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(AudioManager::class.java)
    private var player: MediaPlayer? = null
    private var previousVolume = -1
    private val timeout = Runnable { stop() }

    @Synchronized fun start() {
        stop()
        val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ?: throw CommandError("This phone has no ringtone")
        val p = MediaPlayer()
        try {
            p.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            p.setDataSource(context, sound)
            p.isLooping = true
            p.prepare()
        } catch (e: Exception) {
            p.release()
            throw e
        }
        previousVolume = audio.getStreamVolume(AudioManager.STREAM_ALARM)
        audio.setStreamVolume(AudioManager.STREAM_ALARM, audio.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
        p.start()
        player = p
        vibrator()?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 600, 400), 0))
        main.postDelayed(timeout, 30_000)
    }

    @Synchronized fun stop() {
        main.removeCallbacks(timeout)
        player?.run { stop(); release() } ?: return
        player = null
        vibrator()?.cancel()
        audio.setStreamVolume(AudioManager.STREAM_ALARM, previousVolume, 0)
    }

    private fun vibrator(): Vibrator? = context.getSystemService(Vibrator::class.java)
}
