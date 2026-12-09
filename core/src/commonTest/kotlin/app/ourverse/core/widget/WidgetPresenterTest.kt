package app.ourverse.core.widget

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Instant

class WidgetPresenterTest {
    private val presenter = WidgetPresenter()

    private fun snapshot(
        startedOn: String = "2026-12-01",
        timeZone: String = "Asia/Ho_Chi_Minh",
        me: String? = "Minh",
        partner: String? = "Lan",
    ) = WidgetSnapshotCodec.encode(
        WidgetSnapshot(coupleId = "c1", startedOn = startedOn, timeZone = timeZone, myName = me, partnerName = partner, updatedAt = "2026-12-09T17:00:00Z"),
    )

    private fun at(iso: String) = Instant.parse(iso).toEpochMilliseconds()

    @Test
    fun countsInCoupleTimezoneNotDeviceUtc() {
        // 2026-12-09T17:30Z is already 2026-12-10 00:30 in Ho Chi Minh City.
        val d = presenter.displayAt(snapshot(), at("2026-12-09T17:30:00Z"))
        assertFalse(d.placeholder)
        assertEquals(9, d.daysTogether)
        assertEquals("Minh & Lan", d.names)
        assertEquals(1, d.nextAnniversaryYears)
        assertEquals("2027-12-01", d.nextAnniversaryIso)
        assertEquals(356, d.daysUntilNextAnniversary)
    }

    @Test
    fun placeholderWhenAbsentCorruptNewerSchemaOrInvalid() {
        assertTrue(presenter.displayAt(null, 0).placeholder)
        assertTrue(presenter.displayAt("", 0).placeholder)
        assertTrue(presenter.displayAt("{not json", 0).placeholder)
        assertTrue(presenter.displayAt(snapshot().replace("\"schema\":1", "\"schema\":2"), 0).placeholder)
        assertTrue(presenter.displayAt(snapshot(timeZone = "Mars/Olympus"), 0).placeholder)
        assertTrue(presenter.displayAt(snapshot(startedOn = "2026-13-40"), 0).placeholder)
    }

    @Test
    fun deviceClockBeforeStartDateShowsPlaceholderInsteadOfCrashing() {
        assertTrue(presenter.displayAt(snapshot(), at("2026-11-30T00:00:00Z")).placeholder)
    }

    @Test
    fun hiddenOrMissingNamesRenderEmpty() {
        assertEquals("", presenter.displayAt(snapshot(me = null, partner = null), at("2026-12-09T00:00:00Z")).names)
        assertEquals("", presenter.displayAt(snapshot(partner = " "), at("2026-12-09T00:00:00Z")).names)
    }

    @Test
    fun celebratesMilestoneAndAnniversaryOnTheDay() {
        val hundred = presenter.displayAt(snapshot(startedOn = "2026-09-01"), at("2026-12-10T05:00:00Z"))
        assertEquals(100, hundred.daysTogether)
        assertEquals(100, hundred.celebratingDays)
        val year = presenter.displayAt(snapshot(startedOn = "2025-12-10"), at("2026-12-10T05:00:00Z"))
        assertEquals(1, year.celebratingYears)
    }

    @Test
    fun snapshotNeverCarriesMoreThanTheContract() {
        val json = snapshot()
        val keys = Regex("\"(\\w+)\":").findAll(json).map { it.groupValues[1] }.toSet()
        assertEquals(setOf("schema", "coupleId", "startedOn", "timeZone", "myName", "partnerName", "updatedAt"), keys)
    }

    @Test
    fun timelineMidnightsFollowCoupleTimezoneIncludingDst() {
        val hcm = presenter.nextMidnights(snapshot(), at("2026-12-09T12:00:00Z"), 2)
        assertEquals(listOf(at("2026-12-09T17:00:00Z"), at("2026-12-10T17:00:00Z")), hcm)

        // New York springs forward on 2027-03-14; midnights are 5h then 4h after UTC midnight.
        val ny = presenter.nextMidnights(snapshot(timeZone = "America/New_York"), at("2027-03-13T12:00:00Z"), 2)
        assertEquals(listOf(at("2027-03-14T05:00:00Z"), at("2027-03-15T04:00:00Z")), ny)

        assertTrue(presenter.nextMidnights(null, 0, 3).isEmpty())
    }

    @Test
    fun decodeIgnoresUnknownFieldsFromSameSchema() {
        val withExtra = snapshot().replace("{", "{\"theme\":\"dark\",")
        assertNull(WidgetSnapshotCodec.decode("null"))
        assertEquals("c1", WidgetSnapshotCodec.decode(withExtra)?.coupleId)
    }
}
