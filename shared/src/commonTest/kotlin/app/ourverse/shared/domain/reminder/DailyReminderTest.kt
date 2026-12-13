package app.ourverse.shared.domain.reminder

import app.ourverse.shared.presentation.RootState
import kotlinx.datetime.TimeZone
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlin.time.Instant

class DailyReminderTest {
    private val saigon = TimeZone.of("Asia/Ho_Chi_Minh")
    private val newYork = TimeZone.of("America/New_York")
    private val at20 = ReminderSettings(enabled = true)

    @Test
    fun firesLaterTodayWhenTheTimeHasNotPassed() {
        val now = Instant.parse("2026-12-13T05:00:00Z") // 12:00 in Saigon
        assertEquals(Instant.parse("2026-12-13T13:00:00Z"), DailyReminder.nextTrigger(now, saigon, at20))
    }

    @Test
    fun firesTomorrowOnceTodaysTimeHasPassedOrIsNow() {
        val exactly = Instant.parse("2026-12-13T13:00:00Z") // 20:00 in Saigon
        assertEquals(Instant.parse("2026-12-14T13:00:00Z"), DailyReminder.nextTrigger(exactly, saigon, at20))
        val late = Instant.parse("2026-12-13T16:59:00Z") // 23:59
        assertEquals(Instant.parse("2026-12-14T13:00:00Z"), DailyReminder.nextTrigger(late, saigon, at20))
    }

    @Test
    fun keepsTheWallClockTimeAcrossDaylightSavingChanges() {
        // New York switches to EDT on 2027-03-14; 20:00 stays 20:00 local (UTC offset −5 → −4).
        val before = Instant.parse("2027-03-13T12:00:00Z")
        assertEquals(Instant.parse("2027-03-14T01:00:00Z"), DailyReminder.nextTrigger(before, newYork, at20))
        val after = Instant.parse("2027-03-14T12:00:00Z")
        assertEquals(Instant.parse("2027-03-15T00:00:00Z"), DailyReminder.nextTrigger(after, newYork, at20))
    }

    @Test
    fun aTimeSkippedBySpringForwardFiresRightAfterTheGap() {
        val s = ReminderSettings(enabled = true, hour = 2, minute = 30)
        val now = Instant.parse("2027-03-14T05:00:00Z") // 00:00 EST on the gap day
        assertEquals(Instant.parse("2027-03-14T07:00:00Z"), DailyReminder.nextTrigger(now, newYork, s), "03:00 EDT")
    }

    @Test
    fun onlyScheduledWhenEnabledAndInAnActiveSpace() {
        assertTrue(DailyReminder.shouldSchedule(at20, RootState.Ready))
        assertFalse(DailyReminder.shouldSchedule(ReminderSettings(), RootState.Ready), "off by default")
        RootState.entries.filter { it != RootState.Ready }.forEach {
            assertFalse(DailyReminder.shouldSchedule(at20, it), "$it")
        }
    }

    @Test
    fun invalidTimesAreRejectedAndRestoredToTheDefault() {
        assertFailsWith<IllegalArgumentException> { ReminderSettings(hour = 24) }
        assertEquals(ReminderSettings(enabled = true), ReminderSettings.restore(true, 99, -1))
        assertEquals(ReminderSettings(false, 7, 45), ReminderSettings.restore(false, 7, 45))
    }
}
