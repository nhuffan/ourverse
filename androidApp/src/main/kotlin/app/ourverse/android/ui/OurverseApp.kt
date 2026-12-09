package app.ourverse.android.ui

import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.ourverse.android.R
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.presentation.AppController
import app.ourverse.shared.presentation.AppUiState
import app.ourverse.shared.presentation.LoveCounterFacade
import app.ourverse.shared.presentation.LoveCounterState
import app.ourverse.shared.presentation.RootState

/** Routes on the shared root state (spec §3) — the same state machine iOS renders. */
@Composable
fun OurverseApp(controller: AppController?) {
    if (controller == null) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(32.dp)) {
                Text(stringResource(R.string.config_missing_title), style = MaterialTheme.typography.titleLarge)
                Text(stringResource(R.string.config_missing_body), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        return
    }
    val state by controller.state.collectAsStateWithLifecycle()

    // Spec §8: bootstrap again whenever the app returns to the foreground.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        val root = controller.state.value.root
        if (root != RootState.Loading && root != RootState.SignedOut) controller.refresh()
    }

    AnimatedContent(targetState = state.root, label = "root") { root ->
        when (root) {
            RootState.SignedOut -> state.otpEmail?.let { OtpScreen(state, controller, it) } ?: SignInScreen(state, controller)
            RootState.NeedsProfile -> ProfileScreen(state, controller)
            RootState.Unpaired -> PairScreen(state, controller)
            RootState.WaitingPartner -> InviteScreen(state, controller)
            RootState.NeedsRelationshipSetup -> RelationshipSetupScreen(state, controller)
            RootState.Ready -> MainTabs(state, controller)
            RootState.Loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        }
    }
}

private enum class Tab(@StringRes val label: Int, val icon: ImageVector) {
    Home(R.string.tab_home, OurverseIcons.Home),
    Diary(R.string.tab_diary, OurverseIcons.Book),
    Questions(R.string.tab_questions, OurverseIcons.Question),
    Us(R.string.tab_us, OurverseIcons.Heart),
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MainTabs(state: AppUiState, controller: AppController) {
    var selected by rememberSaveable { mutableIntStateOf(0) }
    val tab = Tab.entries[selected]
    Scaffold(
        topBar = { LargeTopAppBar(title = { Text(stringResource(tab.label)) }) },
        bottomBar = {
            NavigationBar {
                Tab.entries.forEachIndexed { i, t ->
                    NavigationBarItem(
                        selected = selected == i,
                        onClick = { selected = i },
                        icon = { Icon(t.icon, contentDescription = null) },
                        label = { Text(stringResource(t.label)) },
                    )
                }
            }
        },
    ) { padding ->
        Box(Modifier.padding(padding).fillMaxSize()) {
            when (tab) {
                Tab.Home -> state.couple?.let { HomeScreen(it) }
                Tab.Us -> UsScreen(state, controller)
                else -> ComingSoon()
            }
        }
    }
}

@Composable
private fun HomeScreen(couple: Couple) {
    val start = couple.startedOnIso ?: return
    val zone = couple.timeZone ?: return
    // Recomputed when the server version changes (partner edited the date) — spec LOVE-01.
    val summary = remember(couple.version, start, zone) { LoveCounterFacade().summary(start, zone) }
    HomeContent(summary)
}

@Composable
private fun HomeContent(state: LoveCounterState) {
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
                Modifier.fillMaxWidth().padding(24.dp).semantics { contentDescription = "${state.daysTogether} $days" },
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
                    Text(formatDays(state.daysTogether), fontSize = 52.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                    Text(days, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        Text(
            stringResource(R.string.since_date, state.startedOnIso),
            style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
        Card(
            shape = RoundedCornerShape(24.dp),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(stringResource(R.string.next_anniversary_title, state.nextAnniversaryYears), style = MaterialTheme.typography.titleMedium)
                    Text(state.nextAnniversaryIso, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Text(
                    pluralStringResource(R.plurals.days_left, state.daysUntilNextAnniversary, state.daysUntilNextAnniversary),
                    color = MaterialTheme.colorScheme.tertiary,
                    fontWeight = FontWeight.SemiBold,
                )
            }
        }
    }
}

@Composable
private fun UsScreen(state: AppUiState, controller: AppController) {
    var confirmDisconnect by remember { mutableStateOf(false) }
    val partnerName = state.partner?.displayName ?: stringResource(R.string.partner_fallback)
    val rowColors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Row {
                Avatar(state.profile?.displayName?.take(1)?.uppercase().orEmpty(), listOf(Color(0xFF5AC8FA), Color(0xFF3A6DF0)), 56)
                Avatar(
                    state.partner?.displayName?.take(1)?.uppercase().orEmpty(),
                    listOf(Color(0xFFFFB37B), Color(0xFFFF5E8A)),
                    56,
                    Modifier.offset(x = (-10).dp),
                )
            }
            Text(
                "${state.profile?.displayName.orEmpty()} & ${state.partner?.displayName.orEmpty()}",
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(top = 8.dp),
            )
        }
        SectionLabel(R.string.relationship)
        Card(shape = RoundedCornerShape(24.dp)) {
            ListItem(
                trailingContent = { Text(state.couple?.startedOnIso ?: "—") },
                colors = rowColors,
            ) { Text(stringResource(R.string.start_date)) }
            HorizontalDivider()
            ListItem(
                trailingContent = { Text(state.couple?.timeZone ?: "—") },
                colors = rowColors,
            ) { Text(stringResource(R.string.shared_timezone)) }
        }
        SectionLabel(R.string.account)
        Card(shape = RoundedCornerShape(24.dp)) {
            ListItem(
                colors = rowColors,
                modifier = Modifier.clickable(onClick = controller::signOut),
            ) { Text(stringResource(R.string.sign_out), color = MaterialTheme.colorScheme.primary) }
        }
        Card(shape = RoundedCornerShape(24.dp)) {
            ListItem(
                colors = rowColors,
                modifier = Modifier.clickable { confirmDisconnect = true },
            ) { Text(stringResource(R.string.disconnect_ellipsis), color = MaterialTheme.colorScheme.error) }
        }
        Text(
            stringResource(R.string.disconnect_footer),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 8.dp),
        )
        state.error?.let { ErrorBanner(it, controller::dismissError) }
    }
    if (confirmDisconnect) {
        AlertDialog(
            onDismissRequest = { confirmDisconnect = false },
            title = { Text(stringResource(R.string.disconnect_title, partnerName)) },
            text = { Text(stringResource(R.string.disconnect_body)) },
            confirmButton = {
                TextButton(onClick = { confirmDisconnect = false; controller.disconnect() }) {
                    Text(stringResource(R.string.disconnect), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmDisconnect = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun SectionLabel(@StringRes text: Int) {
    Text(
        stringResource(text),
        style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(start = 8.dp, top = 8.dp),
    )
}

@Composable
private fun ComingSoon() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(stringResource(R.string.coming_soon), color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

private fun formatDays(n: Int): String = n.toString().reversed().chunked(3).joinToString(".").reversed()

@Preview
@Composable
private fun HomePreview() {
    OurverseTheme(dark = true) { HomeContent(LoveCounterFacade().summary("2023-07-10", "Asia/Ho_Chi_Minh")) }
}
