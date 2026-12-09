package app.ourverse.shared.domain.love

import app.ourverse.shared.presentation.LoveCounterFacade
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Clock
import kotlin.time.Instant

private class FixedClock(private val instant: Instant) : Clock {
    override fun now(): Instant = instant
}

private fun d(iso: String) = LocalDate.parse(iso)

class LoveCalendarTest {

    @Test
    fun dayZeroOnStartDate() {
        val s = LoveCalendar.summaryOn(d("2023-07-10"), d("2023-07-10"))
        assertEquals(0, s.daysTogether)
        assertTrue(s.celebrationsToday.isEmpty())
    }

    @Test
    fun designReferenceValue() {
        val s = LoveCalendar.summaryOn(d("2023-07-10"), d("2026-12-09"))
        assertEquals(1248, s.daysTogether)
        assertEquals(4, s.nextAnniversary.value)
        assertEquals(d("2027-07-10"), s.nextAnniversary.date)
        assertEquals(213, s.nextAnniversary.daysUntil)
        assertNull(s.nextDayMilestone, "1000 is the last day milestone")
    }

    @Test
    fun yearBoundary() {
        assertEquals(1, LoveCalendar.elapsedDays(d("2025-12-31"), d("2026-01-01")))
    }

    @Test
    fun futureStartDateIsInvalid() {
        assertEquals(
            StartDateValidation.FutureDate,
            LoveCalendar.validateStartDate(d("2026-12-10"), d("2026-12-09")),
        )
        assertEquals(
            StartDateValidation.Valid,
            LoveCalendar.validateStartDate(d("2026-12-09"), d("2026-12-09")),
        )
        assertFailsWith<IllegalArgumentException> {
            LoveCalendar.elapsedDays(d("2026-12-10"), d("2026-12-09"))
        }
    }

    @Test
    fun leapDayAnniversaryObservedFeb28InNonLeapYears() {
        val start = d("2024-02-29")
        assertEquals(d("2025-02-28"), LoveCalendar.anniversaryDate(start, 1))
        assertEquals(d("2028-02-29"), LoveCalendar.anniversaryDate(start, 4))

        val before = LoveCalendar.summaryOn(start, d("2025-02-27"))
        assertEquals(d("2025-02-28"), before.nextAnniversary.date)
        assertEquals(1, before.nextAnniversary.daysUntil)

        val onDay = LoveCalendar.summaryOn(start, d("2025-02-28"))
        assertTrue(Celebration.Anniversary(1) in onDay.celebrationsToday)
        assertEquals(d("2026-02-28"), onDay.nextAnniversary.date, "next is strictly after today")
    }

    @Test
    fun dayMilestonesStrictlyAfterTodayAndCelebratedOnTheDay() {
        val start = d("2026-01-01")
        val dayBefore = LoveCalendar.summaryOn(start, d("2026-04-10")) // day 99
        assertEquals(99, dayBefore.daysTogether)
        assertEquals(100, dayBefore.nextDayMilestone?.value)
        assertEquals(1, dayBefore.nextDayMilestone?.daysUntil)

        val onDay = LoveCalendar.summaryOn(start, d("2026-04-11"))
        assertTrue(Celebration.Days(100) in onDay.celebrationsToday)
        assertEquals(200, onDay.nextDayMilestone?.value)
    }

    @Test
    fun dstTransitionDoesNotSkipOrRepeatADay() {
        val ny = TimeZone.of("America/New_York")
        // 2026-03-08 is the US spring-forward day; 07:30Z = 03:30 EDT on Mar 8.
        val cal = LoveCalendar(FixedClock(Instant.parse("2026-03-08T07:30:00Z")))
        val s = cal.summary(Relationship(d("2026-03-07"), ny))
        assertEquals(d("2026-03-08"), s.today)
        assertEquals(1, s.daysTogether)

        // Fall back: 2026-11-01 05:30Z = 01:30 EDT/EST ambiguity, still Nov 1.
        val fall = LoveCalendar(FixedClock(Instant.parse("2026-11-01T05:30:00Z")))
        assertEquals(1, fall.summary(Relationship(d("2026-10-31"), ny)).daysTogether)
    }

    @Test
    fun partnersInDifferentTimezonesGetTheSameCountFromTheCoupleTimezone() {
        // 18:00Z is already Dec 10 in Ho Chi Minh but still Dec 9 in Los Angeles.
        val clock = FixedClock(Instant.parse("2026-12-09T18:00:00Z"))
        val couple = Relationship(d("2023-07-10"), TimeZone.of("Asia/Ho_Chi_Minh"))
        val a = LoveCalendar(clock).summary(couple)
        val b = LoveCalendar(clock).summary(couple)
        assertEquals(a, b)
        assertEquals(1249, a.daysTogether)

        val la = LoveCalendar(clock).summary(couple.copy(timeZone = TimeZone.of("America/Los_Angeles")))
        assertEquals(1248, la.daysTogether)
    }

    @Test
    fun facadeMatchesDomain() {
        val clock = FixedClock(Instant.parse("2026-12-09T05:00:00Z"))
        val state = LoveCounterFacade(clock).summary("2023-07-10", "Asia/Ho_Chi_Minh")
        assertEquals(1248, state.daysTogether)
        assertEquals("2027-07-10", state.nextAnniversaryIso)
        assertEquals(213, state.daysUntilNextAnniversary)
        assertEquals(0, state.nextDayMilestone)
        assertTrue(state.progressToNextAnniversary in 0.41..0.42)
    }
}
