package com.example.mybrev_flutter

import android.Manifest
import android.app.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

private const val CHANNEL = "reading-reminders"
private const val TAP = "mybrev.reading.TAP"
private const val FIRE = "mybrev.reading.FIRE"
private const val PERMISSION = 5317
private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

private fun allowed(context: Context): Boolean {
    val manager = context.getSystemService(NotificationManager::class.java)
    if (Build.VERSION.SDK_INT >= 33 &&
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) return false
    if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return false
    return Build.VERSION.SDK_INT < 26 ||
        manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
}

class ReadingChannel(private val activity: Activity) {
    private lateinit var channel: MethodChannel
    private var ready = false
    private var initial: String? = null
    private var request: MethodChannel.Result? = null

    fun consume(intent: Intent) {
        if (intent.action != TAP || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val token = intent.getStringExtra("reading") ?: return
        intent.removeExtra("reading")
        if (ready) channel.invokeMethod("tap", token) else initial = token
    }

    fun permissionResult(code: Int): Boolean {
        if (code != PERMISSION) return false
        request?.success(allowed(activity))
        request = null
        return true
    }

    fun register(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "mybrev/reading-reminders")
        consume(activity.intent)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    ready = true
                    result.success(initial)
                    initial = null
                }
                "allowed" -> {
                    if (call.arguments == true && Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                        request == null
                    ) {
                        request = result
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION)
                    } else result.success(allowed(activity))
                }
                "replace" -> {
                    ReadingAlarms().sync(activity, call.arguments as List<*>)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}

/// One inexact wakeup for the entire queue. Recompute wall times after each
/// delivery and on system clock changes, even with no running Flutter engine.
class ReadingAlarms : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        sync(context, fire = intent.action == FIRE)
    }

    fun sync(context: Context, rows: List<*>? = null, fire: Boolean = false) {
        val prefs = context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
        val old = JSONObject(prefs.getString("queue", "{}")!!)
        val queue = if (rows == null) old else JSONObject().apply {
            for (row in rows) {
                val entry = JSONObject(row as Map<*, *>)
                put(entry.getString("token"), entry)
            }
        }
        val notifications = context.getSystemService(NotificationManager::class.java)
        for (key in old.keys()) {
            val previous = old.getJSONObject(key)
            val item = queue.optJSONObject(key)
            if (item == null || item.getString("from") != previous.getString("from") ||
                item.getInt("minute") != previous.getInt("minute")
            ) notifications.cancel(key, 1)
        }
        val now = System.currentTimeMillis()
        val date = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val today = date.format(now)
        var earliest = Long.MAX_VALUE
        for (key in queue.keys()) {
            val item = queue.getJSONObject(key)
            val minute = item.getInt("minute")
            val from = item.getString("from")
            val previous = old.optJSONObject(key)
            var last = previous?.optString("last") ?: ""
            val pending = previous?.optLong("next") ?: 0L
            val unchanged = previous?.optInt("minute") == minute && previous.optString("from") == from
            if (fire && pending in 1..now && date.format(pending) == today &&
                today >= from && last != today && allowed(context)
            ) {
                show(context, notifications, key)
                last = today
            }
            val next = Calendar.getInstance().apply {
                time = date.parse(maxOf(from, today))!!
                set(Calendar.HOUR_OF_DAY, minute / 60)
                set(Calendar.MINUTE, minute % 60)
                if (timeInMillis <= now || date.format(time) == last) add(Calendar.DAY_OF_MONTH, 1)
            }
            // Opening the app while an inexact alarm is pending must not skip it.
            val at = if (rows != null && unchanged && pending in 1..now &&
                date.format(pending) == today && last != today
            ) pending else next.timeInMillis
            item.put("last", last).put("next", at)
            earliest = minOf(earliest, at)
        }
        prefs.edit().putString("queue", queue.toString()).apply()
        val alarm = context.getSystemService(AlarmManager::class.java)
        val wake = PendingIntent.getBroadcast(context, 0,
            Intent(context, ReadingAlarms::class.java).setAction(FIRE), FLAGS)
        if (earliest == Long.MAX_VALUE) alarm.cancel(wake)
        else alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, earliest, wake)
    }

    @Suppress("DEPRECATION")
    private fun show(context: Context, manager: NotificationManager, key: String) {
        val open = Intent(context, MainActivity::class.java).apply {
            action = TAP
            addCategory(key)
            putExtra("reading", key)
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL, "Планы чытання", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, CHANNEL)
        } else Notification.Builder(context)
        val note = builder.setSmallIcon(R.drawable.ic_reading)
            .setContentTitle("Планы чытання")
            .setContentText("Час для чытання Бібліі")
            .setContentIntent(PendingIntent.getActivity(context, 0, open, FLAGS))
            .setAutoCancel(true).build()
        manager.notify(key, 1, note)
    }
}
