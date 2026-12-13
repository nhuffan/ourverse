package app.ourverse.android.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.AtomicFile
import androidx.core.content.edit
import androidx.glance.appwidget.updateAll
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import app.ourverse.core.widget.WidgetPresenter
import app.ourverse.shared.presentation.AppUiState
import app.ourverse.shared.presentation.WidgetBridge
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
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
        set(value) = prefs.edit { putBoolean(KEY_HIDE_NAMES, value) }

    /** Language tag the widgets were last drawn in. */
    var drawnLanguage: String?
        get() = prefs.getString(KEY_DRAWN_LANGUAGE, null)
        set(value) = prefs.edit { putString(KEY_DRAWN_LANGUAGE, value) }

    private companion object {
        const val KEY_HIDE_NAMES = "hideNames"
        const val KEY_DRAWN_LANGUAGE = "drawnLanguage"
    }
}

/** Redraws every Ourverse widget from the current snapshot, and records the language they use. */
suspend fun updateAllWidgets(context: Context) {
    WidgetRefresh.tick.value++
    LoveCounterWidget().updateAll(context)
    NextMomentWidget().updateAll(context)
    WidgetPrefs(context).drawnLanguage = context.widgetLanguage()
}

/**
 * Redraws the widgets if the app or device language changed since they were drawn. Widgets otherwise
 * keep their old language until the next snapshot change or midnight refresh.
 */
suspend fun refreshWidgetsIfLanguageChanged(context: Context) {
    if (WidgetPrefs(context).drawnLanguage != context.widgetLanguage()) updateAllWidgets(context)
}

private fun Context.widgetLanguage(): String = resources.configuration.locales[0].toLanguageTag()

/**
 * Device language change while the app is not open. A per-app language change has no usable
 * broadcast (it needs a system permission); the app redraws on its next start instead.
 */
class WidgetLanguageReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_LOCALE_CHANGED) return
        val pending = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                updateAllWidgets(context.applicationContext)
            } finally {
                pending.finish()
            }
        }
    }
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
