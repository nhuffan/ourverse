package app.ourverse.shared.presentation

import app.ourverse.core.widget.WidgetSnapshot
import app.ourverse.core.widget.WidgetSnapshotCodec
import app.ourverse.shared.domain.model.CoupleStatus
import kotlin.time.Clock

/** What the platform should do with widget storage. `json == null` with `changed` means "clear". */
data class WidgetWrite(val changed: Boolean, val json: String?)

/**
 * Decides the widget snapshot from app state (WID-01/02). Platforms persist [WidgetWrite.json]
 * (App Group file on iOS, app-private file on Android) and reload widgets only when [WidgetWrite.changed].
 *
 * - Ready with a start date → counter snapshot (names only when not hidden).
 * - Signed out, unpaired, waiting, disconnected → clear, so the widget shows the generic placeholder.
 * - Loading (launch, offline bootstrap) → keep whatever is stored: the widget keeps counting offline.
 */
class WidgetBridge(private val clock: Clock) {
    constructor() : this(Clock.System)

    fun snapshotFor(state: AppUiState, hideNames: Boolean): WidgetSnapshot? {
        if (state.root != RootState.Ready) return null
        val couple = state.couple?.takeIf { it.status == CoupleStatus.active } ?: return null
        val start = couple.startedOnIso ?: return null
        val zone = couple.timeZone ?: return null
        return WidgetSnapshot(
            coupleId = couple.id,
            startedOn = start,
            timeZone = zone,
            myName = state.profile?.displayName.takeUnless { hideNames },
            partnerName = state.partner?.displayName.takeUnless { hideNames },
            updatedAt = clock.now().toString(),
        )
    }

    fun update(state: AppUiState, hideNames: Boolean, previousJson: String?): WidgetWrite {
        if (state.root == RootState.Loading) return WidgetWrite(changed = false, json = previousJson)
        val previous = WidgetSnapshotCodec.decode(previousJson)
        val next = snapshotFor(state, hideNames)
            ?: return WidgetWrite(changed = previousJson != null, json = null)
        // updatedAt alone is not a reason to rewrite the file and reload every widget.
        if (previous != null && previous.copy(updatedAt = "") == next.copy(updatedAt = "")) {
            return WidgetWrite(changed = false, json = previousJson)
        }
        return WidgetWrite(changed = true, json = WidgetSnapshotCodec.encode(next))
    }
}
