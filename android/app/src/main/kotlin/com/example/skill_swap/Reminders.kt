package com.example.skill_swap

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray

/** Session reminders that appear even when the app is closed. */
object Reminders {
    const val OPEN_SCHEDULE = "openSchedule"
    private const val CHANNEL = "reminders"
    private const val SAVED = "saved"

    private fun prefs(context: Context) =
        context.getSharedPreferences("session_reminders", Context.MODE_PRIVATE)

    private fun saved(context: Context) = JSONArray(prefs(context).getString(SAVED, "[]"))

    /** [json] is a list of {at, title, body}, with "at" in milliseconds. */
    fun replace(context: Context, json: String) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        for (index in 0 until saved(context).length()) {
            alarms.cancel(alarm(context, index, "", ""))
        }
        prefs(context).edit().putString(SAVED, json).apply()
        schedule(context)
    }

    /** Also runs after a restart or app update, when Android drops alarms. */
    fun schedule(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()
        val items = saved(context)
        for (index in 0 until items.length()) {
            val item = items.getJSONObject(index)
            val at = item.getLong("at")
            if (at <= System.currentTimeMillis()) continue
            val intent = alarm(context, index, item.getString("title"), item.getString("body"))
            if (exact) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
            }
        }
    }

    private fun alarm(context: Context, index: Int, title: String, body: String) =
        PendingIntent.getBroadcast(
            context,
            index,
            Intent(context, ReminderReceiver::class.java)
                .putExtra("index", index)
                .putExtra("title", title)
                .putExtra("body", body),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    fun show(context: Context, intent: Intent) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    "Session reminders",
                    NotificationManager.IMPORTANCE_HIGH,
                ),
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        }
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .putExtra(OPEN_SCHEDULE, true)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        manager.notify(
            7000 + intent.getIntExtra("index", 0),
            builder
                .setSmallIcon(android.R.drawable.ic_popup_reminder)
                .setContentTitle(intent.getStringExtra("title"))
                .setContentText(intent.getStringExtra("body"))
                .setCategory(Notification.CATEGORY_REMINDER)
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // Only the system can send an action here; alarms carry none.
        if (intent.action == null) Reminders.show(context, intent) else Reminders.schedule(context)
    }
}
