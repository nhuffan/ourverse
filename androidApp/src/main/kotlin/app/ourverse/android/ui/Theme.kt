package app.ourverse.android.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// Concept C · "Hai vì sao" — brand palette is locked (no dynamic color) to keep the identity.
private val NightScheme = darkColorScheme(
    primary = Color(0xFFC6BFFF),
    onPrimary = Color(0xFF2C2273),
    primaryContainer = Color(0xFF433A8B),
    onPrimaryContainer = Color(0xFFE4DFFF),
    secondaryContainer = Color(0xFF4A4068),
    onSecondaryContainer = Color(0xFFE8DEFF),
    tertiary = Color(0xFFFFA8C9),
    tertiaryContainer = Color(0xFF7A2E5C),
    onTertiaryContainer = Color(0xFFFFD8EB),
    background = Color(0xFF121318),
    surface = Color(0xFF121318),
    surfaceContainer = Color(0xFF1F1F27),
    surfaceContainerHigh = Color(0xFF292931),
    onSurface = Color(0xFFE5E1E9),
    onSurfaceVariant = Color(0xFFC8C5D0),
    outlineVariant = Color(0xFF47464F),
)

private val DawnScheme = lightColorScheme(
    primary = Color(0xFF5B4FC4),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFE4DFFF),
    onPrimaryContainer = Color(0xFF170065),
    secondaryContainer = Color(0xFFE5DEF9),
    onSecondaryContainer = Color(0xFF1D1A2C),
    tertiary = Color(0xFFC2306E),
    tertiaryContainer = Color(0xFFFFD8EB),
    onTertiaryContainer = Color(0xFF3B0727),
    background = Color(0xFFFCF8FF),
    surface = Color(0xFFFCF8FF),
    surfaceContainer = Color(0xFFF0EBF7),
    surfaceContainerHigh = Color(0xFFEAE6F2),
    onSurface = Color(0xFF1C1B21),
    onSurfaceVariant = Color(0xFF47464F),
    outlineVariant = Color(0xFFC8C5D0),
)

@Composable
fun OurverseTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (dark) NightScheme else DawnScheme, content = content)
}
