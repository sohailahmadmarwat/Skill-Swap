package com.example.skill_swap

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log

/** Rings for a call while the app is open, following the phone's silent mode. */
object Ringer {
    private var player: MediaPlayer? = null
    private var vibrator: Vibrator? = null

    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    fun start(context: Context) {
        stop()
        val mode = context.getSystemService(AudioManager::class.java).ringerMode
        if (mode == AudioManager.RINGER_MODE_SILENT) return
        vibrate(context)
        if (mode != AudioManager.RINGER_MODE_NORMAL) return
        val sound = RingtoneManager.getActualDefaultRingtoneUri(
            context,
            RingtoneManager.TYPE_RINGTONE,
        ) ?: return
        try {
            player = MediaPlayer().apply {
                setAudioAttributes(attributes)
                setDataSource(context, sound)
                isLooping = true
                setOnPreparedListener { if (player === it) it.start() }
                prepareAsync()
            }
        } catch (error: Exception) {
            // For example a ringtone on a removed memory card. It still vibrates.
            Log.w("Ringer", "Ringtone not played", error)
            player?.release()
            player = null
        }
    }

    private fun vibrate(context: Context) {
        val pattern = longArrayOf(0, 1000, 1000)
        @Suppress("DEPRECATION")
        vibrator = (context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator).also {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                it.vibrate(VibrationEffect.createWaveform(pattern, 0), attributes)
            } else {
                it.vibrate(pattern, 0, attributes)
            }
        }
    }

    fun stop() {
        player?.release()
        player = null
        vibrator?.cancel()
        vibrator = null
    }
}
