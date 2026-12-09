package app.ourverse.shared.domain.love

import kotlinx.datetime.DatePeriod
import kotlinx.datetime.LocalDate
import kotlinx.datetime.Month
import kotlinx.datetime.TimeZone
import kotlinx.datetime.daysUntil
import kotlinx.datetime.plus
import kotlinx.datetime.toLocalDateTime
import kotlin.time.Clock

/**
 * Shared calendar math for the love counter (LOVE-01, LOVE-02, §9 of the spec).
 *
 * Rules:
 * - All math is on calendar DATE values in the couple's IANA timezone, never duration / 86400.
 * - Day 0 is the start date itself.
 * - A Feb 29 start date is celebrated on Feb 28 in non-leap years.
 * - "Next" anniversary / milestone is strictly after today; today's celebrations are reported separately.
 */
class LoveCalendar(private val clock: Clock = Clock.System) {

    /** The current calendar date in the couple's timezone, using the injected clock. */
    fun today(timeZone: TimeZone): LocalDate = clock.now().toLocalDateTime(timeZone).date

    fun summary(relationship: Relationship): LoveSummary =
        summaryOn(relationship.startedOn, today(relationship.timeZone))

    companion object {
        val DAY_MILESTONES: List<Int> = listOf(30, 100, 200, 365, 500, 1000)

        fun validateStartDate(startedOn: LocalDate, today: LocalDate): StartDateValidation =
            if (startedOn > today) StartDateValidation.FutureDate else StartDateValidation.Valid

        /** Elapsed calendar days; 0 on the start date. Requires [today] >= [startedOn]. */
        fun elapsedDays(startedOn: LocalDate, today: LocalDate): Int {
            require(startedOn <= today) { "Start date must not be in the future" }
            return startedOn.daysUntil(today)
        }

        /** Date of the [years]-th anniversary, observing Feb 29 on Feb 28 in non-leap years. */
        fun anniversaryDate(startedOn: LocalDate, years: Int): LocalDate {
            require(years >= 0)
            val year = startedOn.year + years
            val isLeapDay = startedOn.month == Month.FEBRUARY && startedOn.day == 29
            return if (isLeapDay && !year.isLeap()) {
                LocalDate(year, Month.FEBRUARY, 28)
            } else {
                LocalDate(year, startedOn.month, startedOn.day)
            }
        }

        fun summaryOn(startedOn: LocalDate, today: LocalDate): LoveSummary {
            val days = elapsedDays(startedOn, today)

            val celebrations = buildList {
                if (days > 0) {
                    DAY_MILESTONES.filter { it == days }.forEach { add(Celebration.Days(it)) }
                }
                val yearsToday = today.year - startedOn.year
                if (yearsToday >= 1 && anniversaryDate(startedOn, yearsToday) == today) {
                    add(Celebration.Anniversary(yearsToday))
                }
            }

            var years = maxOf(1, today.year - startedOn.year)
            while (anniversaryDate(startedOn, years) <= today) years++
            val nextAnniversaryDate = anniversaryDate(startedOn, years)
            val nextAnniversary = Upcoming(
                kind = Upcoming.Kind.ANNIVERSARY,
                value = years,
                date = nextAnniversaryDate,
                daysUntil = today.daysUntil(nextAnniversaryDate),
            )

            val nextMilestone = DAY_MILESTONES.firstOrNull { it > days }?.let { n ->
                val date = startedOn.plus(DatePeriod(days = n))
                Upcoming(Upcoming.Kind.DAYS, n, date, today.daysUntil(date))
            }

            return LoveSummary(
                startedOn = startedOn,
                today = today,
                daysTogether = days,
                nextAnniversary = nextAnniversary,
                nextDayMilestone = nextMilestone,
                celebrationsToday = celebrations,
            )
        }

        private fun Int.isLeap(): Boolean = (this % 4 == 0 && this % 100 != 0) || this % 400 == 0
    }
}

data class Relationship(
    val startedOn: LocalDate,
    val timeZone: TimeZone,
)

data class LoveSummary(
    val startedOn: LocalDate,
    val today: LocalDate,
    val daysTogether: Int,
    val nextAnniversary: Upcoming,
    val nextDayMilestone: Upcoming?,
    val celebrationsToday: List<Celebration>,
) {
    /** Fraction (0..1) of the way from the previous anniversary to the next one. */
    val progressToNextAnniversary: Double
        get() {
            val previous = LoveCalendar.anniversaryDate(startedOn, nextAnniversary.value - 1)
            val span = previous.daysUntil(nextAnniversary.date).coerceAtLeast(1)
            return previous.daysUntil(today).toDouble() / span
        }
}

data class Upcoming(
    val kind: Kind,
    /** Years for an anniversary, days for a day milestone. */
    val value: Int,
    val date: LocalDate,
    val daysUntil: Int,
) {
    enum class Kind { ANNIVERSARY, DAYS }
}

sealed interface Celebration {
    data class Days(val days: Int) : Celebration
    data class Anniversary(val years: Int) : Celebration
}

enum class StartDateValidation { Valid, FutureDate }
