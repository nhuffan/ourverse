package app.ourverse.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import app.ourverse.android.ui.OurverseApp
import app.ourverse.android.ui.OurverseTheme

class MainActivity : ComponentActivity() {
    private val viewModel: OurverseViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContent { OurverseTheme { OurverseApp(viewModel.controller) } }
    }
}
