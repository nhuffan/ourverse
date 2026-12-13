package app.ourverse.shared.domain.reminder

import app.ourverse.shared.presentation.RootState
import kotlinx.datetime.LocalDate
import kotlinx.datetime.LocalDateTime
import kotlinx.datetime.LocalTime
import kotlinx.datetime.TimeZone
import kotlinx.datetime.atStartOfDayIn
import kotlinx.datetime.plus
import kotlinx.datetime.DatePeriod
import kotlinx.datetime.toInstant
import kotlinx.datetime.toLocalDateTime
import kotlin.time.Duration.Companion.hours
import kotlin.time.Instant

/**
 * P1 local daily reminder (D-014). A device-local preference: off by default, fires once a day at
 * [hour]:[minute] in the device's own time zone. The notification text is generic (no names, diary
 * content or answers), so it is safe on a lock screen.
 */
data class ReminderSettings(val enabled: Boolean = false, val hour: Int = DEFAULT_HOUR, val minute: Int = 0) {
    init {
        require(hour in 0..23 && minute in 0..59) { "invalid reminder time" }
    }

    companion object {
        const val DEFAULT_HOUR = 20

        /** Lenient restore from stored values; anything out of range falls back to the default time. */
        fun restore(enabled: Boolean, hour: Int, minute: Int): ReminderSettings =
            if (hour in 0..23 && minute in 0..59) ReminderSettings(enabled, hour, minute) else ReminderSettings(enabled)
    }
}

object DailyReminder {
    /** Route a reminder tap opens (same scheme as widget deep links). */
    const val ROUTE = "ourverse://questions"

    /** Reminders only make sense inside an active space; sign-out, unpairing or disconnect cancels them. */
    fun shouldSchedule(settings: ReminderSettings, root: RootState): Boolean =
        settings.enabled && root == RootState.Ready

    /**
     * Next time strictly after [now] that the reminder fires. On a DST gap day the wall-clock time does not
     * exist, so it fires at the first valid instant after the gap (e.g. 02:30 → 03:00 on spring-forward).
     */
    fun nextTrigger(now: Instant, zone: TimeZone, settings: ReminderSettings): Instant {
        val today = now.toLocalDateTime(zone).date
        val todayAt = at(today, zone, settings)
        return if (todayAt > now) todayAt else at(today.plus(DatePeriod(days = 1)), zone, settings)
    }

    private fun at(date: LocalDate, zone: TimeZone, s: ReminderSettings): Instant {
        val wall = LocalDateTime(date, LocalTime(s.hour, s.minute))
        val instant = wall.toInstant(zone)
        if (instant.toLocalDateTime(zone) == wall) return instant
        // Gap: the wall time was skipped; take the first instant at or after it that exists that day.
        var candidate = date.atStartOfDayIn(zone)
        while (candidate.toLocalDateTime(zone) < wall) candidate += 0.25.hours
        return candidate
    }
}
