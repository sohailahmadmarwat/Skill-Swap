package com.example.skill_swap

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var device: MethodChannel? = null
    private var openSchedule = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        openSchedule = savedInstanceState == null && isReminder(intent)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        // Channel IDs used by push/src/notifications.js. Users can silence
        // each one in the system settings.
        getSystemService(NotificationManager::class.java).createNotificationChannels(
            listOf(
                NotificationChannel(
                    "updates",
                    "Messages, requests and sessions",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
                NotificationChannel(
                    "calls",
                    "Incoming calls",
                    NotificationManager.IMPORTANCE_HIGH,
                ),
            ),
        )
    }

    /** The other end is lib/services/device_bridge.dart. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "skillswap/device")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setReminders" -> {
                    Reminders.replace(applicationContext, call.arguments as String)
                    result.success(null)
                }
                "takeOpenSchedule" -> {
                    result.success(openSchedule)
                    openSchedule = false
                }
                "startScreenShare" -> ScreenShareService.start(this) { error ->
                    if (error == null) result.success(null)
                    else result.error("screen_share", error, null)
                }
                "stopScreenShare" -> {
                    ScreenShareService.stop(this)
                    result.success(null)
                }
                "startRinging" -> {
                    Ringer.start(this)
                    result.success(null)
                }
                "stopRinging" -> {
                    Ringer.stop()
                    result.success(null)
                }
                "showOverLock" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                        setShowWhenLocked(call.arguments as Boolean)
                        setTurnScreenOn(call.arguments as Boolean)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        device = channel
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (isReminder(intent)) device?.invokeMethod("openSchedule", null)
    }

    override fun onDestroy() {
        Ringer.stop()
        super.onDestroy()
    }

    private fun isReminder(intent: Intent?) =
        intent?.getBooleanExtra(Reminders.OPEN_SCHEDULE, false) == true
}
