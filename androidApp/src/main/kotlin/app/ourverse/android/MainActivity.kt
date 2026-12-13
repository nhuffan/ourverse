package app.ourverse.android

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import app.ourverse.android.ui.AppChrome
import app.ourverse.android.ui.DiaryDeps
import app.ourverse.android.ui.OurverseApp
import app.ourverse.android.ui.OurverseTheme
import app.ourverse.android.widget.refreshWidgetsIfLanguageChanged
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val viewModel: OurverseViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) viewModel.open(intent?.dataString)
        val diary = viewModel.diary?.let { DiaryDeps(it, java.io.File(viewModel.draftPhotos.directory)) }
        setContent {
            val route by viewModel.route.collectAsStateWithLifecycle()
            val hideNames by viewModel.hideWidgetNames.collectAsStateWithLifecycle()
            val reminder by viewModel.reminder.collectAsStateWithLifecycle()
            OurverseTheme {
                OurverseApp(
                    viewModel.controller,
                    AppChrome(
                        route, viewModel::routeHandled, hideNames, viewModel::setHideWidgetNames, diary, viewModel.questions,
                        reminder, viewModel::setReminder,
                    ),
                )
            }
        }
    }

    override fun onStart() {
        super.onStart()
        viewModel.setForeground(true)
        lifecycleScope.launch { refreshWidgetsIfLanguageChanged(applicationContext) }
    }

    override fun onStop() {
        viewModel.setForeground(false)
        super.onStop()
    }

    /** Widget or reminder tap while the app is already running (singleTop). */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        viewModel.open(intent.dataString)
    }

    companion object {
        const val HOME_URI = "ourverse://home"
    }
}
