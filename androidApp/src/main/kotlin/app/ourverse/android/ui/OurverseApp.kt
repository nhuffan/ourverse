package app.ourverse.android.ui

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.ourverse.android.R
import app.ourverse.shared.presentation.LoveCounterFacade
import app.ourverse.shared.presentation.LoveCounterState

private enum class Tab(@StringRes val label: Int, val icon: ImageVector) {
    Home(R.string.tab_home, OurverseIcons.Home),
    Diary(R.string.tab_diary, OurverseIcons.Book),
    Questions(R.string.tab_questions, OurverseIcons.Question),
    Us(R.string.tab_us, OurverseIcons.Heart),
}

// Stage 1 demo relationship. Replaced by bootstrap data in Stage 2–3.
private const val DEMO_START = "2023-07-10"
private const val DEMO_TZ = "Asia/Ho_Chi_Minh"

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OurverseApp() {
    var selected by rememberSaveable { mutableIntStateOf(0) }
    val state = remember { LoveCounterFacade().summary(DEMO_START, DEMO_TZ) }

    Scaffold(
        topBar = { TopAppBar(title = { Text("Ourverse") }) },
        bottomBar = {
            NavigationBar {
                Tab.entries.forEachIndexed { i, tab ->
                    NavigationBarItem(
                        selected = selected == i,
                        onClick = { selected = i },
                        icon = { Icon(tab.icon, contentDescription = null) },
                        label = { Text(stringResource(tab.label)) },
                    )
                }
            }
        },
    ) { padding ->
        Box(Modifier.padding(padding).fillMaxSize()) {
            when (Tab.entries[selected]) {
                Tab.Home -> HomeScreen(state)
                else -> ComingSoon()
            }
        }
    }
}

@Composable
private fun HomeScreen(state: LoveCounterState) {
    val days = stringResource(R.string.days_together)
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Card(
            shape = RoundedCornerShape(32.dp),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Box(
                Modifier.fillMaxWidth().padding(24.dp)
                    .semantics { contentDescription = "${state.daysTogether} $days" },
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(
                    progress = { state.progressToNextAnniversary.toFloat() },
                    modifier = Modifier.size(208.dp),
                    strokeWidth = 12.dp,
                    trackColor = MaterialTheme.colorScheme.secondaryContainer,
                    gapSize = 10.dp,
                )
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(
                        formatDays(state.daysTogether),
                        fontSize = 52.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.primary,
                    )
                    Text(days, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        Card(
            shape = RoundedCornerShape(24.dp),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(
                        stringResource(R.string.next_anniversary_title, state.nextAnniversaryYears),
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Text(state.nextAnniversaryIso, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Text(
                    stringResource(R.string.days_left, state.daysUntilNextAnniversary),
                    color = MaterialTheme.colorScheme.tertiary,
                    fontWeight = FontWeight.SemiBold,
                )
            }
        }
        Text(
            stringResource(R.string.demo_note),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun ComingSoon() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(stringResource(R.string.coming_soon), color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

private fun formatDays(n: Int): String =
    n.toString().reversed().chunked(3).joinToString(".").reversed()

@Preview
@Composable
private fun HomePreview() {
    OurverseTheme(dark = true) {
        HomeScreen(LoveCounterFacade().summary(DEMO_START, DEMO_TZ))
    }
}
