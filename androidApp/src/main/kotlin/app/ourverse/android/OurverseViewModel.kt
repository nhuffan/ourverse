package app.ourverse.android

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import app.ourverse.shared.data.remote.SupabaseConfig
import app.ourverse.shared.platform.AndroidSecureStore
import app.ourverse.shared.presentation.AppController
import java.util.Locale

/**
 * Thin Android owner of the shared [AppController]: same state machine as iOS, scoped to the ViewModel.
 * `controller` is null when the build has no Supabase config (UI shows a setup hint instead of crashing).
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
}
