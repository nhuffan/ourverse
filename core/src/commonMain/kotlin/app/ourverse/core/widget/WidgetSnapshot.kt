package app.ourverse.core.widget

import app.ourverse.shared.domain.love.Celebration
import app.ourverse.shared.domain.love.LoveCalendar
import kotlinx.datetime.DatePeriod
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlinx.datetime.atStartOfDayIn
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
