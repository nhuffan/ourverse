package app.ourverse.android.reminder

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import androidx.core.net.toUri
import app.ourverse.android.MainActivity
import app.ourverse.android.R
import app.ourverse.shared.domain.reminder.DailyReminder
import app.ourverse.shared.domain.reminder.ReminderSettings
import app.ourverse.shared.presentation.RootState
import kotlinx.datetime.TimeZone
import kotlin.time.Clock

/**
 * P1 local daily reminder (D-014). The preference lives on this device only. An inexact alarm (10-minute
 * window, no exact-alarm permission) fires once; the receiver posts a generic notification and schedules
 * the next day, so the wall-clock time survives DST and time zone changes. The last known "active space"
 * flag is stored too, so receivers that run without the app (boot, time change) know whether to schedule.
 */
object DailyReminderScheduler {
    private const val PREFS = "ourverse.reminder"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_HOUR = "hour"
    private const val KEY_MINUTE = "minute"
    private const val KEY_ACTIVE = "active"
    const val CHANNEL_ID = "daily_reminder"
    private const val NOTIFICATION_ID = 1001
    private const val WINDOW_MS = 10 * 60_000L

    fun settings(context: Context): ReminderSettings {
        val p = prefs(context)
        return ReminderSettings.restore(
            enabled = p.getBoolean(KEY_ENABLED, false),
            hour = p.getInt(KEY_HOUR, ReminderSettings.DEFAULT_HOUR),
            minute = p.getInt(KEY_MINUTE, 0),
        )
    }

    fun save(context: Context, settings: ReminderSettings) {
        prefs(context).edit {
            putBoolean(KEY_ENABLED, settings.enabled)
            putInt(KEY_HOUR, settings.hour)
            putInt(KEY_MINUTE, settings.minute)
        }
        reschedule(context)
    }

    /** Called on every shared root-state change. Loading says nothing about the space, so it is ignored. */
    fun onRootState(context: Context, root: RootState) {
        if (root == RootState.Loading) return
        val active = root == RootState.Ready
        if (prefs(context).getBoolean(KEY_ACTIVE, false) == active && active) return
        prefs(context).edit { putBoolean(KEY_ACTIVE, active) }
        reschedule(context)
    }

    /** Schedules the next reminder or cancels it, from stored state only (safe from any receiver). */
    fun reschedule(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val pending = alarmIntent(context)
        val settings = settings(context)
        if (!isWanted(context)) {
            alarms.cancel(pending)
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
            return
        }
        val next = DailyReminder.nextTrigger(Clock.System.now(), TimeZone.currentSystemDefault(), settings)
        alarms.setWindow(AlarmManager.RTC_WAKEUP, next.toEpochMilliseconds(), WINDOW_MS, pending)
    }

    /** Enabled here and the user was in an active space when the app last knew. */
    fun isWanted(context: Context): Boolean {
        val root = if (prefs(context).getBoolean(KEY_ACTIVE, false)) RootState.Ready else RootState.SignedOut
        return DailyReminder.shouldSchedule(settings(context), root)
    }

    fun canNotify(context: Context): Boolean =
        (Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            NotificationManagerCompat.from(context).areNotificationsEnabled()

    internal fun post(context: Context) {
        if (!canNotify(context)) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, context.getString(R.string.reminder_channel), NotificationManager.IMPORTANCE_DEFAULT),
        )
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(Intent.ACTION_VIEW, DailyReminder.ROUTE.toUri(), context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_widget_heart)
            .setContentTitle(context.getString(R.string.app_name))
            .setContentText(context.getString(R.string.reminder_body))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC) // text is generic by design
            .build()
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Permission revoked between the check and the post; nothing to show.
        }
    }

    private fun alarmIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context, 0, Intent(context, DailyReminderReceiver::class.java),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

/** The alarm itself: show the reminder, then schedule tomorrow's. */
class DailyReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (DailyReminderScheduler.isWanted(context)) DailyReminderScheduler.post(context)
        DailyReminderScheduler.reschedule(context)
    }
}

/** Alarms do not survive reboot or app updates, and a time zone change moves the wall-clock time. */
class DailyReminderRescheduleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_TIME_CHANGED -> DailyReminderScheduler.reschedule(context)
        }
    }
}
