package app.ourverse.android

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import app.ourverse.android.reminder.DailyReminderScheduler
import app.ourverse.android.widget.WidgetPrefs
import app.ourverse.android.widget.WidgetSync
import app.ourverse.shared.data.local.AndroidDraftPhotoStore
import app.ourverse.shared.data.local.androidLocalDatabase
import app.ourverse.shared.data.remote.SupabaseConfig
import app.ourverse.shared.domain.reminder.DailyReminder
import app.ourverse.shared.domain.reminder.ReminderSettings
import app.ourverse.shared.platform.AndroidSecureStore
import app.ourverse.shared.presentation.AppController
import app.ourverse.shared.presentation.DiaryController
import app.ourverse.shared.presentation.QuestionController
import app.ourverse.shared.presentation.Ourverse
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import java.util.Locale

/**
 * Thin Android owner of the shared [Ourverse] graph: same state machines as iOS, scoped to the ViewModel.
 * `controller` is null when the build has no Supabase config (UI shows a setup hint instead of crashing).
 * Also mirrors state into the widget snapshot and carries widget deep links to the UI.
 */
class OurverseViewModel(app: Application) : AndroidViewModel(app) {
    /** Draft photos (private, no-backup storage) — the photo processor writes here. */
    val draftPhotos = AndroidDraftPhotoStore(app)

    private val services: Ourverse? =
        if (BuildConfig.SUPABASE_URL.isBlank() || BuildConfig.SUPABASE_PUBLISHABLE_KEY.isBlank()) {
            null
        } else {
            Ourverse.create(
                config = SupabaseConfig(BuildConfig.SUPABASE_URL, BuildConfig.SUPABASE_PUBLISHABLE_KEY),
                secureStore = AndroidSecureStore(app),
                deviceLocale = Locale.getDefault().toLanguageTag(),
                database = androidLocalDatabase(app),
                photos = draftPhotos,
                scope = viewModelScope,
            )
        }
    val controller: AppController? = services?.app
    val diary: DiaryController? = services?.diary
    val questions: QuestionController? = services?.questions

    private val widgetPrefs = WidgetPrefs(app)
    private val _hideWidgetNames = MutableStateFlow(widgetPrefs.hideNames)
    val hideWidgetNames: StateFlow<Boolean> = _hideWidgetNames.asStateFlow()

    /** P1 daily reminder (D-014): device-local preference shown in the Us tab. */
    private val _reminder = MutableStateFlow(DailyReminderScheduler.settings(app))
    val reminder: StateFlow<ReminderSettings> = _reminder.asStateFlow()

    /** Pending deep-link route ("home") from a widget tap; the UI consumes it once. */
    private val _route = MutableStateFlow<String?>(null)
    val route: StateFlow<String?> = _route.asStateFlow()

    init {
        controller?.let { c ->
            viewModelScope.launch {
                combine(c.state, _hideWidgetNames) { state, hide -> state to hide }
                    .collect { (state, hide) -> WidgetSync.apply(app, state, hide) }
            }
            viewModelScope.launch {
                c.state.collect { DailyReminderScheduler.onRootState(app, it.root) }
            }
        }
    }

    fun setHideWidgetNames(hide: Boolean) {
        widgetPrefs.hideNames = hide
        _hideWidgetNames.value = hide
    }

    fun setReminder(settings: ReminderSettings) {
        DailyReminderScheduler.save(getApplication(), settings)
        _reminder.value = settings
    }

    fun open(uri: String?) {
        if (uri == MainActivity.HOME_URI) _route.value = "home"
        if (uri == DailyReminder.ROUTE) _route.value = "questions"
    }

    fun routeHandled() { _route.value = null }

    /** Spec §8: realtime signals + periodic refresh only while the app is visible. */
    fun setForeground(active: Boolean) { services?.setForeground(active) }
}
