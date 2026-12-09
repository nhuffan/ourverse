package app.ourverse.shared.presentation

import app.ourverse.shared.domain.love.Celebration
import app.ourverse.shared.domain.love.LoveCalendar
import app.ourverse.shared.domain.love.Relationship
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlin.time.Clock

/**
 * Platform-friendly entry point (plain Strings / Ints) so Swift, Kotlin/Android and the widgets
 * all call the exact same calculator. Dates are ISO-8601 (yyyy-MM-dd), timezones are IANA ids.
 */
class LoveCounterFacade(clock: Clock) {
    /** System clock; exported to Swift as `LoveCounterFacade()`. */
    constructor() : this(Clock.System)

    private val calendar = LoveCalendar(clock)

    fun summary(startedOnIso: String, timeZoneId: String): LoveCounterState {
        val summary = calendar.summary(
            Relationship(LocalDate.parse(startedOnIso), TimeZone.of(timeZoneId)),
        )
        return LoveCounterState(
            daysTogether = summary.daysTogether,
            startedOnIso = summary.startedOn.toString(),
            todayIso = summary.today.toString(),
            nextAnniversaryYears = summary.nextAnniversary.value,
            nextAnniversaryIso = summary.nextAnniversary.date.toString(),
            daysUntilNextAnniversary = summary.nextAnniversary.daysUntil,
            progressToNextAnniversary = summary.progressToNextAnniversary,
            nextDayMilestone = summary.nextDayMilestone?.value ?: 0,
            daysUntilNextDayMilestone = summary.nextDayMilestone?.daysUntil ?: -1,
            celebratingDays = summary.celebrationsToday.filterIsInstance<Celebration.Days>()
                .firstOrNull()?.days ?: 0,
            celebratingYears = summary.celebrationsToday.filterIsInstance<Celebration.Anniversary>()
                .firstOrNull()?.years ?: 0,
        )
    }
}

/** 0 / -1 mean "none" to keep the Objective-C/Swift surface free of nullable boxed Ints. */
data class LoveCounterState(
    val daysTogether: Int,
    val startedOnIso: String,
    val todayIso: String,
    val nextAnniversaryYears: Int,
    val nextAnniversaryIso: String,
    val daysUntilNextAnniversary: Int,
    val progressToNextAnniversary: Double,
    val nextDayMilestone: Int,
    val daysUntilNextDayMilestone: Int,
    val celebratingDays: Int,
    val celebratingYears: Int,
)
