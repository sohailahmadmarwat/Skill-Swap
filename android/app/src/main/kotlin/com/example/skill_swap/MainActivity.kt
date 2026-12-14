package com.example.skill_swap

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        // Channel IDs used by functions/notifications.js. Users can silence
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
}
