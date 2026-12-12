package app.ourverse.shared.presentation

import app.ourverse.shared.data.sync.ChangeKind
import app.ourverse.shared.data.sync.ChangeSignals
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Spec §8 sync triggers while the app is in the foreground: realtime invalidation signals for the live
 * couple (pending or active) and a periodic refresh as fallback when the socket is down. In the
 * background nothing runs; launch/foreground refreshes are handled by the controllers' bind.
 */
class SyncCoordinator(
    private val signals: ChangeSignals,
    private val scope: CoroutineScope,
    private val refreshApp: () -> Unit,
    private val refreshDiary: () -> Unit,
    private val refreshQuestions: () -> Unit,
    private val periodMillis: Long = PERIOD_MS,
) {
    private var foreground = false
    private var coupleId: String? = null
    private var signalJob: Job? = null
    private var timerJob: Job? = null

    fun setForeground(active: Boolean) {
        if (active == foreground) return
        foreground = active
        restart()
    }

    /** Live couple of the signed-in user (pending or active), null otherwise. */
    fun setCouple(id: String?) {
        if (id == coupleId) return
        coupleId = id
        restart()
    }

    private fun restart() {
        signalJob?.cancel()
        timerJob?.cancel()
        signalJob = null
        timerJob = null
        val couple = coupleId
        if (!foreground || couple == null) return
        signalJob = scope.launch {
            var first = true
            runCatching {
                signals.changes(couple).collect { kind ->
                    when (kind) {
                        ChangeKind.Diary -> refreshDiary()
                        ChangeKind.Questions -> refreshQuestions()
                        ChangeKind.Couple -> refreshApp()
                        ChangeKind.Connected -> {
                            // The first subscription follows a bind that already refreshed.
                            if (!first) {
                                refreshApp()
                                refreshDiary()
                                refreshQuestions()
                            }
                            first = false
                        }
                    }
                }
            }
        }
        timerJob = scope.launch {
            while (isActive) {
                delay(periodMillis)
                refreshApp()
                refreshDiary()
                refreshQuestions()
            }
        }
    }

    private companion object {
        const val PERIOD_MS = 60_000L
    }
}
