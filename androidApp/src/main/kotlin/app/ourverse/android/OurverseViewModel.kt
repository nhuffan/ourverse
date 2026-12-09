package app.ourverse.android

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import app.ourverse.android.widget.WidgetPrefs
import app.ourverse.android.widget.WidgetSync
import app.ourverse.shared.data.remote.SupabaseConfig
import app.ourverse.shared.platform.AndroidSecureStore
import app.ourverse.shared.presentation.AppController
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import java.util.Locale

/**
 * Thin Android owner of the shared [AppController]: same state machine as iOS, scoped to the ViewModel.
 * `controller` is null when the build has no Supabase config (UI shows a setup hint instead of crashing).
 * Also mirrors state into the widget snapshot and carries widget deep links to the UI.
 */
class OurverseViewModel(app: Application) : AndroidViewModel(app) {
    val controller: AppController? =
        if (BuildConfig.SUPABASE_URL.isBlank() || BuildConfig.SUPABASE_PUBLISHABLE_KEY.isBlank()) {
            null
        } else {
            AppController.create(
                config = SupabaseConfig(BuildConfig.SUPABASE_URL, BuildConfig.SUPABASE_PUBLISHABLE_KEY),
                secureStore = AndroidSecureStore(app),
                deviceLocale = Locale.getDefault().toLanguageTag(),
                scope = viewModelScope,
            )
        }

    private val widgetPrefs = WidgetPrefs(app)
    private val _hideWidgetNames = MutableStateFlow(widgetPrefs.hideNames)
    val hideWidgetNames: StateFlow<Boolean> = _hideWidgetNames.asStateFlow()

    /** Pending deep-link route ("home") from a widget tap; the UI consumes it once. */
    private val _route = MutableStateFlow<String?>(null)
    val route: StateFlow<String?> = _route.asStateFlow()

    init {
        controller?.let { c ->
            viewModelScope.launch {
                combine(c.state, _hideWidgetNames) { state, hide -> state to hide }
                    .collect { (state, hide) -> WidgetSync.apply(app, state, hide) }
            }
        }
    }

    fun setHideWidgetNames(hide: Boolean) {
        widgetPrefs.hideNames = hide
        _hideWidgetNames.value = hide
    }

    fun open(uri: String?) {
        if (uri == MainActivity.HOME_URI) _route.value = "home"
    }

    fun routeHandled() { _route.value = null }
}
