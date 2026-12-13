package app.ourverse.core.widget

import app.ourverse.shared.domain.love.Celebration
import app.ourverse.shared.domain.love.LoveCalendar
import app.ourverse.shared.domain.love.Upcoming
import kotlinx.datetime.DatePeriod
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlinx.datetime.atStartOfDayIn
import kotlinx.datetime.daysUntil
import kotlinx.datetime.plus
import kotlinx.datetime.toLocalDateTime
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlin.time.Instant

/**
 * Widget snapshot contract (spec §9, WID-01/02). Written by the app after a sync, read by the widgets.
 * Holds only what the counter needs: never tokens, emails, diary content or answers.
 * Names are optional and omitted when the user turns on "hide names on widget".
 */
@Serializable
data class WidgetSnapshot(
    val schema: Int = SCHEMA,
    val coupleId: String,
    val startedOn: String,
    val timeZone: String,
    val myName: String? = null,
    val partnerName: String? = null,
    val updatedAt: String,
) {
    companion object {
        const val SCHEMA = 1
    }
}

object WidgetSnapshotCodec {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    fun encode(snapshot: WidgetSnapshot): String = json.encodeToString(WidgetSnapshot.serializer(), snapshot)

    /** Null for a missing, corrupt, newer-schema or semantically invalid snapshot → widget shows the placeholder. */
    fun decode(raw: String?): WidgetSnapshot? {
        if (raw.isNullOrBlank()) return null
        val s = runCatching { json.decodeFromString(WidgetSnapshot.serializer(), raw) }.getOrNull() ?: return null
        if (s.schema != WidgetSnapshot.SCHEMA) return null
        if (runCatching { LocalDate.parse(s.startedOn); TimeZone.of(s.timeZone) }.isFailure) return null
        return s
    }
}

/** Everything a widget draws, as plain values (0 = none) so Swift and Glance stay trivial. */
data class WidgetDisplay(
    val placeholder: Boolean,
    /** "Minh & Lan", or "" when names are hidden / unknown. */
    val names: String,
    val daysTogether: Int,
    val startedOnIso: String,
    val nextAnniversaryYears: Int,
    val nextAnniversaryIso: String,
    val daysUntilNextAnniversary: Int,
    val progressToNextAnniversary: Double,
    val celebratingDays: Int,
    val celebratingYears: Int,
    /**
     * The sooner of the next day milestone and the next anniversary (P1.4 "next moment" widget).
     * An anniversary wins a tie. [nextMomentValue] is years for an anniversary, days otherwise.
     */
    val nextMomentIsAnniversary: Boolean = false,
    val nextMomentValue: Int = 0,
    val nextMomentIso: String = "",
    val daysUntilNextMoment: Int = 0,
    /** Fraction (0..1) of the way from the latest past moment (or the start date) to the next one. */
    val progressToNextMoment: Double = 0.0,
) {
    companion object {
        val Placeholder = WidgetDisplay(true, "", 0, "", 0, "", 0, 0.0, 0, 0)
    }
}

/**
 * Pure widget logic shared by WidgetKit and Glance: same calculator as the app, evaluated at an
 * explicit instant so iOS can pre-compute timeline entries for upcoming midnights.
 */
class WidgetPresenter {
    fun displayAt(snapshotJson: String?, epochMillis: Long): WidgetDisplay {
        val s = WidgetSnapshotCodec.decode(snapshotJson) ?: return WidgetDisplay.Placeholder
        val zone = TimeZone.of(s.timeZone)
        val start = LocalDate.parse(s.startedOn)
        val today = Instant.fromEpochMilliseconds(epochMillis).toLocalDateTime(zone).date
        // A device clock behind the start date cannot produce a meaningful count.
        if (today < start) return WidgetDisplay.Placeholder
        val summary = LoveCalendar.summaryOn(start, today)
        val names = listOfNotNull(s.myName, s.partnerName).filter { it.isNotBlank() }
        val anniversary = summary.nextAnniversary
        val next = summary.nextDayMilestone?.takeIf { it.date < anniversary.date } ?: anniversary
        // Latest moment on or before today: the previous anniversary (the start date before year one)
        // or the latest day milestone already reached.
        val previous = listOfNotNull(
            LoveCalendar.anniversaryDate(start, anniversary.value - 1),
            LoveCalendar.DAY_MILESTONES.lastOrNull { it <= summary.daysTogether }?.let { start.plus(DatePeriod(days = it)) },
        ).max()
        val span = previous.daysUntil(next.date).coerceAtLeast(1)
        return WidgetDisplay(
            placeholder = false,
            names = if (names.size == 2) names.joinToString(" & ") else "",
            daysTogether = summary.daysTogether,
            startedOnIso = s.startedOn,
            nextAnniversaryYears = summary.nextAnniversary.value,
            nextAnniversaryIso = summary.nextAnniversary.date.toString(),
            daysUntilNextAnniversary = summary.nextAnniversary.daysUntil,
            progressToNextAnniversary = summary.progressToNextAnniversary,
            celebratingDays = summary.celebrationsToday.filterIsInstance<Celebration.Days>().firstOrNull()?.days ?: 0,
            celebratingYears = summary.celebrationsToday.filterIsInstance<Celebration.Anniversary>().firstOrNull()?.years ?: 0,
            nextMomentIsAnniversary = next.kind == Upcoming.Kind.ANNIVERSARY,
            nextMomentValue = next.value,
            nextMomentIso = next.date.toString(),
            daysUntilNextMoment = next.daysUntil,
            progressToNextMoment = previous.daysUntil(today).toDouble() / span,
        )
    }

    /**
     * The next [count] local midnights in the couple's timezone strictly after [fromEpochMillis],
     * as epoch millis. Empty for the placeholder (nothing changes at midnight).
     */
    fun nextMidnights(snapshotJson: String?, fromEpochMillis: Long, count: Int): List<Long> {
        val s = WidgetSnapshotCodec.decode(snapshotJson) ?: return emptyList()
        val zone = TimeZone.of(s.timeZone)
        val today = Instant.fromEpochMilliseconds(fromEpochMillis).toLocalDateTime(zone).date
        return (1..count).map { today.plus(DatePeriod(days = it)).atStartOfDayIn(zone).toEpochMilliseconds() }
    }
}
