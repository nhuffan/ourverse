package app.ourverse.shared.presentation

import app.ourverse.shared.data.sync.ChangeKind
import app.ourverse.shared.data.sync.ChangeSignals
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals

class SyncCoordinatorTest {
    private class FakeSignals : ChangeSignals {
        val flow = MutableSharedFlow<ChangeKind>(extraBufferCapacity = 16)
        val subscribed = mutableListOf<String>()
        val unsubscribed = mutableListOf<String>()
        override fun changes(coupleId: String) = flow
            .onStart { subscribed += coupleId }
            .onCompletion { unsubscribed += coupleId }
    }

    private val calls = mutableListOf<String>()

    private fun TestScope.coordinator(signals: FakeSignals) = SyncCoordinator(
        signals = signals,
        // backgroundScope: the endless timer is cancelled when the test ends instead of being run forever.
        scope = backgroundScope,
        refreshApp = { calls += "app" },
        refreshDiary = { calls += "diary" },
        refreshQuestions = { calls += "questions" },
        periodMillis = 60_000,
    )

    @Test
    fun subscribesOnlyWhileForegroundAndPaired() = runTest {
        val s = FakeSignals()
        val c = coordinator(s)
        c.setCouple("c1"); runCurrent()
        assertEquals(emptyList(), s.subscribed)
        c.setForeground(true); runCurrent()
        assertEquals(listOf("c1"), s.subscribed)
        c.setForeground(false); runCurrent()
        assertEquals(listOf("c1"), s.unsubscribed)
        c.setForeground(true); runCurrent()
        c.setCouple(null); runCurrent()
        assertEquals(listOf("c1", "c1"), s.unsubscribed)
        c.setCouple("c2"); runCurrent()
        assertEquals(listOf("c1", "c1", "c2"), s.subscribed)
    }

    @Test
    fun eachSignalRefreshesOnlyWhatChanged() = runTest {
        val s = FakeSignals()
        val c = coordinator(s)
        c.setCouple("c1"); c.setForeground(true); runCurrent()
        s.flow.emit(ChangeKind.Connected); runCurrent()
        assertEquals(emptyList(), calls, "first subscription follows a bind that already refreshed")
        s.flow.emit(ChangeKind.Diary); runCurrent()
        s.flow.emit(ChangeKind.Questions); runCurrent()
        s.flow.emit(ChangeKind.Couple); runCurrent()
        assertEquals(listOf("diary", "questions", "app"), calls)
        calls.clear()
        s.flow.emit(ChangeKind.Connected); runCurrent()
        assertEquals(listOf("app", "diary", "questions"), calls, "reconnect refreshes everything")
    }

    @Test
    fun periodicFallbackRunsOnlyInForeground() = runTest {
        val s = FakeSignals()
        val c = coordinator(s)
        c.setCouple("c1"); c.setForeground(true); runCurrent()
        advanceTimeBy(60_001); runCurrent()
        assertEquals(listOf("app", "diary", "questions"), calls)
        calls.clear()
        c.setForeground(false); runCurrent()
        advanceTimeBy(180_000); runCurrent()
        assertEquals(emptyList(), calls)
    }
}
