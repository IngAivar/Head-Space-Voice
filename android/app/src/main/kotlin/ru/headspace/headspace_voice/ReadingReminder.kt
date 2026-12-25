package ru.headspace.headspace_voice

import android.app.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/**
 * Schedules a local evening reminder and restores it after a reboot.
 * (Планирует вечернее напоминание и восстанавливает его после перезагрузки.)
 */
class ReadingReminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!context.getSharedPreferences("reading", Context.MODE_PRIVATE).getBoolean("reminder", false)) return
        scheduleReading(context, true)
        if (intent.action != "reading.remind") return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel("reading", "Чтение", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, "reading")
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        manager.notify(31, builder.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Время читать").setContentText("Продолжите чтение в Headspace Voice")
            .setAutoCancel(true).setContentIntent(open).build())
    }
}

internal fun scheduleReading(context: Context, enabled: Boolean) {
    val alarm = context.getSystemService(AlarmManager::class.java)
    val intent = Intent(context, ReadingReminder::class.java).setAction("reading.remind")
    val pending = PendingIntent.getBroadcast(context, 31, intent, PendingIntent.FLAG_IMMUTABLE)
    alarm.cancel(pending)
    if (!enabled) {
        context.getSystemService(NotificationManager::class.java).cancel(31)
        return
    }
    val next = Calendar.getInstance().apply {
        set(Calendar.HOUR_OF_DAY, 20)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
        if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DAY_OF_MONTH, 1)
    }
    alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pending)
}
