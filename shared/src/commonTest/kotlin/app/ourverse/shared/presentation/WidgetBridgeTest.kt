package app.ourverse.shared.presentation

import app.ourverse.core.widget.WidgetSnapshotCodec
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.domain.model.CoupleStatus
import app.ourverse.shared.domain.model.PartnerProfile
import app.ourverse.shared.domain.model.Profile
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Clock
import kotlin.time.Instant

class WidgetBridgeTest {
    private class MutableClock(var now: Instant) : Clock { override fun now() = now }

    private val clock = MutableClock(Instant.parse("2026-12-09T17:00:00Z"))
    private val bridge = WidgetBridge(clock)

    private val ready = AppUiState(
        root = RootState.Ready,
        profile = Profile("me", "Minh", null, "vi"),
        partner = PartnerProfile("p", "Lan", null),
        couple = Couple("c1", CoupleStatus.active, "2026-12-01", "Asia/Ho_Chi_Minh", 3),
    )

    @Test
    fun readyWritesSnapshotWithNames() {
        val w = bridge.update(ready, hideNames = false, previousJson = null)
        assertTrue(w.changed)
        val s = WidgetSnapshotCodec.decode(w.json)!!
        assertEquals("c1", s.coupleId)
        assertEquals("2026-12-01", s.startedOn)
        assertEquals("Minh", s.myName)
        assertEquals("Lan", s.partnerName)
    }

    @Test
    fun hideNamesOmitsThem() {
        val s = WidgetSnapshotCodec.decode(bridge.update(ready, hideNames = true, previousJson = null).json)!!
        assertNull(s.myName)
        assertNull(s.partnerName)
    }

    @Test
    fun unchangedContentDoesNotRewriteEvenWhenTimePasses() {
        val first = bridge.update(ready, false, null).json
        clock.now = Instant.parse("2026-12-10T09:00:00Z")
        val again = bridge.update(ready, false, first)
        assertFalse(again.changed)
        assertEquals(first, again.json)
    }

    @Test
    fun partnerEditingDateOrTogglingNamesRewrites() {
        val first = bridge.update(ready, false, null).json
        val edited = ready.copy(couple = ready.couple!!.copy(startedOnIso = "2026-11-20", version = 4))
        assertTrue(bridge.update(edited, false, first).changed)
        assertTrue(bridge.update(ready, true, first).changed)
    }

    @Test
    fun signedOutUnpairedOrDisconnectedClearsToPlaceholder() {
        val stored = bridge.update(ready, false, null).json
        for (state in listOf(
            AppUiState(root = RootState.SignedOut),
            ready.copy(root = RootState.Unpaired, couple = null, partner = null),
            ready.copy(root = RootState.WaitingPartner),
            ready.copy(couple = ready.couple!!.copy(status = CoupleStatus.disconnected)),
        )) {
            val w = bridge.update(state, false, stored)
            assertTrue(w.changed, "should clear for ${state.root}")
            assertNull(w.json)
        }
        assertFalse(bridge.update(AppUiState(root = RootState.SignedOut), false, null).changed, "already clear")
    }

    @Test
    fun loadingKeepsStoredSnapshotForOfflineLaunch() {
        val stored = bridge.update(ready, false, null).json
        val w = bridge.update(AppUiState(root = RootState.Loading), false, stored)
        assertFalse(w.changed)
        assertEquals(stored, w.json)
    }
}
