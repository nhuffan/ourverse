package app.ourverse.android.widget

import android.content.Context
import android.util.AtomicFile
import androidx.glance.appwidget.updateAll
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import app.ourverse.core.widget.WidgetPresenter
import app.ourverse.shared.presentation.AppUiState
import app.ourverse.shared.presentation.WidgetBridge
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.TimeUnit

/**
 * App-private snapshot file read by the Glance widget (same process). Atomic replace, kept in
 * no-backup storage. Holds only the spec §9 snapshot: no tokens, diary content or answers.
 */
class WidgetSnapshotStore(context: Context) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "widget-snapshot.json"))

    fun read(): String? = try {
        file.readFully().decodeToString()
    } catch (_: FileNotFoundException) {
        null
    }

    fun write(json: String?) {
        if (json == null) {
            file.delete()
            return
        }
        val out = file.startWrite()
        try {
            out.write(json.encodeToByteArray())
            file.finishWrite(out)
        } catch (e: java.io.IOException) {
            file.failWrite(out)
            throw e
        }
    }
}

/** Device-local widget preference (WID-02 "hide names"). */
class WidgetPrefs(context: Context) {
    private val prefs = context.getSharedPreferences("ourverse.widget", Context.MODE_PRIVATE)
    var hideNames: Boolean
        get() = prefs.getBoolean(KEY_HIDE_NAMES, false)
        set(value) = prefs.edit().putBoolean(KEY_HIDE_NAMES, value).apply()

    private companion object {
        const val KEY_HIDE_NAMES = "hideNames"
    }
}

/** Redraws every Ourverse widget from the current snapshot. */
suspend fun updateAllWidgets(context: Context) {
    LoveCounterWidget().updateAll(context)
    NextMomentWidget().updateAll(context)
}

/** Applies the shared [WidgetBridge] decision: persist, redraw widgets, (re)schedule the midnight refresh. */
object WidgetSync {
    private val bridge = WidgetBridge()
    private const val MIDNIGHT_WORK = "ourverse.widget.midnight"

    suspend fun apply(context: Context, state: AppUiState, hideNames: Boolean) {
        val store = WidgetSnapshotStore(context)
        val write = withContext(Dispatchers.IO) {
            bridge.update(state, hideNames, store.read()).also { if (it.changed) store.write(it.json) }
        }
        if (!write.changed) return
        updateAllWidgets(context)
        scheduleMidnight(context, write.json)
    }

    /** Best effort: WorkManager may run late (Doze); the widget is correct again on the next app sync. */
    fun scheduleMidnight(context: Context, json: String?) {
        val wm = WorkManager.getInstance(context)
        val now = System.currentTimeMillis()
        val midnight = WidgetPresenter().nextMidnights(json, now, 1).firstOrNull()
        if (midnight == null) {
            wm.cancelUniqueWork(MIDNIGHT_WORK)
            return
        }
        val request = OneTimeWorkRequestBuilder<MidnightRefreshWorker>()
            .setInitialDelay(midnight - now + TimeUnit.MINUTES.toMillis(1), TimeUnit.MILLISECONDS)
            .build()
        wm.enqueueUniqueWork(MIDNIGHT_WORK, ExistingWorkPolicy.REPLACE, request)
    }
}

class MidnightRefreshWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        updateAllWidgets(applicationContext)
        WidgetSync.scheduleMidnight(applicationContext, WidgetSnapshotStore(applicationContext).read())
        return Result.success()
    }
}
