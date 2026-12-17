package app.ourverse.android.ui

import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Checkbox
import androidx.compose.material3.OutlinedTextField
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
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
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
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
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.platform.LocalConfiguration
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
import app.ourverse.shared.domain.diary.DiaryEntry
import app.ourverse.shared.domain.reminder.ReminderSettings
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.presentation.AppController
import app.ourverse.shared.presentation.AppUiState
import app.ourverse.shared.presentation.LoveCounterFacade
import app.ourverse.shared.presentation.LoveCounterState
import app.ourverse.shared.presentation.QuestionController
import app.ourverse.shared.presentation.RootState
import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.zIndex
import app.ourverse.android.diary.PhotoProcessor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Activity-level inputs that are not part of the shared state machine. */
data class AppChrome(
    /** Pending widget deep link ("home"), consumed once by the tab shell. */
    val route: String? = null,
    val onRouteHandled: () -> Unit = {},
    val hideWidgetNames: Boolean = false,
    val setHideWidgetNames: (Boolean) -> Unit = {},
    /** Shared diary controller and draft photo folder; null without Supabase config. */
    val diary: DiaryDeps? = null,
    /** Shared daily-question controller; null without Supabase config. */
    val questions: QuestionController? = null,
    /** P1 daily reminder preference (device-local, D-014). */
    val reminder: ReminderSettings = ReminderSettings(),
    val setReminder: (ReminderSettings) -> Unit = {},
)

/** Routes on the shared root state (spec §3) — the same state machine iOS renders. */
@Composable
fun OurverseApp(controller: AppController?, chrome: AppChrome = AppChrome()) {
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
            RootState.SignedOut -> SignInScreen(state, controller)
            RootState.NeedsProfile -> ProfileScreen(state, controller)
            RootState.Unpaired -> PairScreen(state, controller)
            RootState.WaitingPartner -> InviteScreen(state, controller)
            RootState.NeedsRelationshipSetup -> RelationshipSetupScreen(state, controller)
            RootState.Ready -> MainTabs(state, controller, chrome)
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
private fun MainTabs(state: AppUiState, controller: AppController, chrome: AppChrome) {
    var selected by rememberSaveable { mutableIntStateOf(0) }
    LaunchedEffect(chrome.route) {
        when (chrome.route) {
            "home" -> selected = Tab.Home.ordinal
            "questions" -> selected = Tab.Questions.ordinal
            else -> return@LaunchedEffect
        }
        chrome.onRouteHandled()
    }
    val tab = Tab.entries[selected]
    // Diary screens pushed above the tab shell (entry detail, draft editor). Saved across rotation.
    var openEntry by rememberSaveable { mutableStateOf<String?>(null) }
    var openDraft by rememberSaveable { mutableStateOf<String?>(null) }
    var openQuestion by rememberSaveable { mutableStateOf<String?>(null) }
    val diary = chrome.diary
    val questions = chrome.questions
    val partnerName = state.partner?.displayName
    if (questions != null) {
        openQuestion?.let { id ->
            QuestionDetailScreen(questions, id, partnerName, onBack = { openQuestion = null })
            return
        }
    }
    if (diary != null) {
        openDraft?.let { id ->
            DiaryEditorScreen(diary, id, onClose = { openDraft = null })
            return
        }
        openEntry?.let { id ->
            DiaryDetailScreen(diary, id, partnerName, onBack = { openEntry = null }, onEdit = { openDraft = it })
            return
        }
    }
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
                Tab.Home -> state.couple?.let { couple ->
                    val latest = diary?.let { it.controller.state.collectAsStateWithLifecycle().value.entries.firstOrNull() }
                    HomeScreen(
                        state, couple, latest, showDiary = diary != null,
                        onOpenDiary = { selected = Tab.Diary.ordinal }, onLoadAvatars = controller::loadAvatars,
                    ) {
                        questions?.let { TodayQuestionCard(it, partnerName) { selected = Tab.Questions.ordinal } }
                    }
                }
                Tab.Diary -> if (diary != null) {
                    DiaryListScreen(diary, partnerName, onOpenEntry = { openEntry = it }, onOpenDraft = { openDraft = it })
                } else ComingSoon()
                Tab.Questions -> if (questions != null) {
                    QuestionsScreen(questions, partnerName, onOpen = { openQuestion = it })
                } else ComingSoon()
                Tab.Us -> UsScreen(state, controller, chrome)
            }
        }
    }
}

@Composable
private fun HomeScreen(
    state: AppUiState,
    couple: Couple,
    latest: DiaryEntry?,
    showDiary: Boolean,
    onOpenDiary: () -> Unit,
    onLoadAvatars: () -> Unit,
    extra: @Composable () -> Unit,
) {
    val start = couple.startedOnIso ?: return
    val zone = couple.timeZone ?: return
    // Recompute when the server version changes (partner edited the date) and whenever the app
    // returns to the foreground, so the count rolls over at the couple's midnight (LOVE-02).
    var resumes by remember { mutableIntStateOf(0) }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { resumes++ }
    val summary = remember(couple.version, start, zone, resumes) { LoveCounterFacade().summary(start, zone) }
    HomeContent(
        summary,
        state.profile?.displayName.orEmpty(),
        state.partner?.displayName.orEmpty(),
        state.stale,
        avatars = AvatarPair(state.profile?.avatarPath, state.partner?.avatarPath, state.avatarUrls, onLoadAvatars),
    ) {
        extra()
        if (showDiary) LatestMemoryCard(latest, onOpenDiary)
    }
}

/** Avatar paths + signed URLs for the header circles (initials when missing). */
private data class AvatarPair(
    val mine: String? = null,
    val partner: String? = null,
    val urls: Map<String, String> = emptyMap(),
    val load: () -> Unit = {},
)

@Composable
private fun HomeContent(
    state: LoveCounterState,
    me: String,
    partner: String,
    stale: Boolean = false,
    avatars: AvatarPair = AvatarPair(),
    extra: @Composable () -> Unit = {},
) {
    val days = stringResource(R.string.days_together)
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            ProfileAvatar(me, avatars.mine, avatars.urls, listOf(Color(0xFF5AC8FA), Color(0xFF3A6DF0)), 32, onNeedUrl = avatars.load)
            ProfileAvatar(
                partner, avatars.partner, avatars.urls, listOf(Color(0xFFFFB37B), Color(0xFFFF5E8A)), 32,
                Modifier.offset(x = (-8).dp), onNeedUrl = avatars.load,
            )
            Column(Modifier.padding(start = 4.dp)) {
                Text("$me & $partner", style = MaterialTheme.typography.titleSmall)
                Text(
                    todayLabel(),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        celebrationText(state)?.let { text ->
            Card(
                shape = RoundedCornerShape(20.dp),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.tertiaryContainer),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(
                    text,
                    style = MaterialTheme.typography.titleSmall,
                    color = MaterialTheme.colorScheme.onTertiaryContainer,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp).align(Alignment.CenterHorizontally),
                )
            }
        }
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
                    Text(formatNumber(state.daysTogether), fontSize = 52.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                    Text(days, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        Text(
            stringResource(R.string.since_date, shortDate(state.startedOnIso)),
            style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
        UpcomingCard(
            title = stringResource(R.string.next_anniversary_title, state.nextAnniversaryYears),
            date = shortDate(state.nextAnniversaryIso),
            daysLeft = state.daysUntilNextAnniversary,
        )
        if (state.nextDayMilestone > 0) {
            UpcomingCard(
                title = stringResource(R.string.milestone_title, formatNumber(state.nextDayMilestone)),
                date = null,
                daysLeft = state.daysUntilNextDayMilestone,
            )
        }
        extra()
        if (stale) {
            Text(
                stringResource(R.string.stale_data),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.align(Alignment.CenterHorizontally),
            )
        }
    }
}

@Composable
private fun UpcomingCard(title: String, date: String?, daysLeft: Int) {
    Card(
        shape = RoundedCornerShape(24.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.titleMedium)
                if (date != null) Text(date, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Text(
                pluralStringResource(R.plurals.days_left, daysLeft, daysLeft),
                color = MaterialTheme.colorScheme.tertiary,
                fontWeight = FontWeight.SemiBold,
            )
        }
    }
}

@Composable
private fun celebrationText(s: LoveCounterState): String? = when {
    s.celebratingYears > 0 -> pluralStringResource(R.plurals.celebrate_years, s.celebratingYears, s.celebratingYears)
    s.celebratingDays > 0 -> stringResource(R.string.celebrate_days, formatNumber(s.celebratingDays))
    s.daysTogether == 0 -> stringResource(R.string.first_day)
    else -> null
}

@Composable
private fun todayLabel(): String {
    val locale = LocalConfiguration.current.locales[0]
    return remember(locale) {
        java.time.LocalDate.now().format(java.time.format.DateTimeFormatter.ofPattern("EEEE, d MMMM", locale))
            .replaceFirstChar { it.titlecase(locale) }
    }
}

@Composable
private fun UsScreen(state: AppUiState, controller: AppController, chrome: AppChrome) {
    var confirmDisconnect by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var editingDate by remember { mutableStateOf(false) }
    var editingName by remember { mutableStateOf(false) }
    var editingZone by remember { mutableStateOf(false) }
    var avatarOptions by remember { mutableStateOf(false) }
    var cropping by remember { mutableStateOf<Bitmap?>(null) }
    var unreadable by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            val bitmap = withContext(Dispatchers.Default) {
                runCatching { PhotoProcessor.decodeUpright(context.contentResolver, uri, 2048) }.getOrNull()
            }
            if (bitmap != null) cropping = bitmap else unreadable = true
        }
    }
    val pickPhoto = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    val editAvatar = { if (state.profile?.avatarPath == null) pickPhoto() else avatarOptions = true }
    val partnerName = state.partner?.displayName ?: stringResource(R.string.partner_fallback)
    val rowColors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Row {
                val avatarLabel = stringResource(R.string.avatar_title)
                Box(
                    Modifier
                        .zIndex(1f)
                        .clickable(enabled = !state.busy && state.profile != null, onClickLabel = avatarLabel) { editAvatar() }
                        .semantics { contentDescription = avatarLabel },
                ) {
                    ProfileAvatar(
                        state.profile?.displayName, state.profile?.avatarPath, state.avatarUrls,
                        listOf(Color(0xFF5AC8FA), Color(0xFF3A6DF0)), 56, onNeedUrl = controller::loadAvatars,
                    )
                    Box(
                        Modifier.align(Alignment.BottomEnd).size(22.dp)
                            .background(MaterialTheme.colorScheme.primary, CircleShape)
                            .border(2.dp, MaterialTheme.colorScheme.surface, CircleShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (state.busy) {
                            CircularProgressIndicator(Modifier.size(12.dp), strokeWidth = 2.dp, color = MaterialTheme.colorScheme.onPrimary)
                        } else {
                            Icon(OurverseIcons.Camera, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimary, modifier = Modifier.size(12.dp))
                        }
                    }
                }
                ProfileAvatar(
                    state.partner?.displayName, state.partner?.avatarPath, state.avatarUrls,
                    listOf(Color(0xFFFFB37B), Color(0xFFFF5E8A)), 56,
                    Modifier.offset(x = (-10).dp), onNeedUrl = controller::loadAvatars,
                )
            }
            Text(
                "${state.profile?.displayName.orEmpty()} & ${state.partner?.displayName.orEmpty()}",
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(top = 8.dp),
            )
        }
        // AUTH-02: display name stays editable after onboarding.
        SectionLabel(R.string.profile_section)
        Card(shape = RoundedCornerShape(24.dp)) {
            ListItem(
                trailingContent = { Text(state.profile?.displayName.orEmpty()) },
                colors = rowColors,
                modifier = Modifier.clickable(enabled = state.profile != null) { editingName = true },
            ) { Text(stringResource(R.string.display_name)) }
            HorizontalDivider()
            ListItem(
                trailingContent = {
                    Text(stringResource(if (state.profile?.avatarPath == null) R.string.avatar_none else R.string.avatar_set))
                },
                colors = rowColors,
                modifier = Modifier.clickable(enabled = !state.busy && state.profile != null) { editAvatar() },
            ) { Text(stringResource(R.string.avatar_title)) }
        }
        Footnote(R.string.avatar_footer)
        SectionLabel(R.string.relationship)
        Card(shape = RoundedCornerShape(24.dp)) {
            // LOVE-01: either active member can change it (optimistic version check on the server).
            ListItem(
                trailingContent = { Text(state.couple?.startedOnIso?.let(::shortDate) ?: "—") },
                colors = rowColors,
                modifier = Modifier.clickable(enabled = state.couple?.startedOnIso != null) { editingDate = true },
            ) { Text(stringResource(R.string.start_date)) }
            HorizontalDivider()
            ListItem(
                trailingContent = { Text(state.couple?.timeZone ?: "—") },
                colors = rowColors,
                modifier = Modifier.clickable(enabled = state.couple?.startedOnIso != null) { editingZone = true },
            ) { Text(stringResource(R.string.shared_timezone)) }
        }
        Footnote(R.string.timezone_footer)
        SectionLabel(R.string.language)
        Card(shape = RoundedCornerShape(24.dp)) {
            ListItem(
                trailingContent = { Text(stringResource(R.string.language_value)) },
                colors = rowColors,
                modifier = Modifier.clickable { openLanguageSettings(context) },
            ) { Text(stringResource(R.string.language)) }
        }
        Footnote(R.string.language_footer)
        ReminderSection(chrome, rowColors)
        SectionLabel(R.string.widget_section)
        Card(shape = RoundedCornerShape(24.dp)) {
            ListItem(
                trailingContent = { Switch(checked = chrome.hideWidgetNames, onCheckedChange = null) },
                colors = rowColors,
                modifier = Modifier.toggleable(
                    value = chrome.hideWidgetNames,
                    role = Role.Switch,
                    onValueChange = chrome.setHideWidgetNames,
                ),
            ) { Text(stringResource(R.string.hide_names)) }
        }
        Footnote(R.string.widget_footer)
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
            HorizontalDivider()
            ListItem(
                colors = rowColors,
                modifier = Modifier.clickable { confirmDelete = true },
            ) { Text(stringResource(R.string.delete_account_ellipsis), color = MaterialTheme.colorScheme.error) }
        }
        Footnote(R.string.disconnect_footer)
        state.error?.let { ErrorBanner(it, controller::dismissError) }
    }
    if (avatarOptions) {
        AlertDialog(
            onDismissRequest = { avatarOptions = false },
            title = { Text(stringResource(R.string.avatar_title)) },
            confirmButton = {
                TextButton(onClick = { avatarOptions = false; pickPhoto() }) { Text(stringResource(R.string.avatar_choose)) }
            },
            dismissButton = {
                TextButton(onClick = { avatarOptions = false; controller.removeAvatar() }) {
                    Text(stringResource(R.string.avatar_remove), color = MaterialTheme.colorScheme.error)
                }
            },
        )
    }
    cropping?.let { bitmap ->
        AvatarCropDialog(
            source = bitmap,
            onDismiss = { cropping = null },
            onDone = { jpeg -> cropping = null; controller.setAvatar(jpeg) },
        )
    }
    if (unreadable) {
        AlertDialog(
            onDismissRequest = { unreadable = false },
            text = { Text(stringResource(R.string.avatar_unreadable)) },
            confirmButton = { TextButton(onClick = { unreadable = false }) { Text(stringResource(android.R.string.ok)) } },
        )
    }
    val couple = state.couple
    if (editingDate && couple?.startedOnIso != null && couple.timeZone != null) {
        EditStartDateDialog(
            currentIso = couple.startedOnIso!!,
            timeZone = couple.timeZone!!,
            onDismiss = { editingDate = false },
            onSave = { iso ->
                editingDate = false
                controller.saveRelationship(iso, couple.timeZone!!)
            },
        )
    }
    if (editingName) {
        EditNameDialog(
            current = state.profile?.displayName.orEmpty(),
            onDismiss = { editingName = false },
            onSave = { editingName = false; controller.saveProfile(it) },
        )
    }
    if (editingZone && couple?.startedOnIso != null && couple.timeZone != null) {
        TimeZoneDialog(
            current = couple.timeZone!!,
            onDismiss = { editingZone = false },
            onPick = { zone ->
                editingZone = false
                if (zone != couple.timeZone) controller.saveRelationship(couple.startedOnIso!!, zone)
            },
        )
    }
    if (confirmDelete) {
        DeleteAccountDialog(
            partnerName = partnerName,
            onDismiss = { confirmDelete = false },
            onConfirm = { confirmDelete = false; controller.deleteAccount() },
        )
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

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EditStartDateDialog(currentIso: String, timeZone: String, onDismiss: () -> Unit, onSave: (String) -> Unit) {
    // Material DatePicker works in UTC-midnight millis; "today" is judged in the couple's timezone.
    val todayUtc = remember(timeZone) {
        java.time.LocalDate.now(java.time.ZoneId.of(timeZone)).atStartOfDay(java.time.ZoneOffset.UTC).toInstant().toEpochMilli()
    }
    val pickerState = rememberDatePickerState(
        initialSelectedDateMillis = java.time.LocalDate.parse(currentIso).atStartOfDay(java.time.ZoneOffset.UTC).toInstant().toEpochMilli(),
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= todayUtc
        },
    )
    val selectedIso = pickerState.selectedDateMillis?.let {
        java.time.Instant.ofEpochMilli(it).atZone(java.time.ZoneOffset.UTC).toLocalDate().toString()
    }
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(enabled = selectedIso != null && selectedIso != currentIso, onClick = { selectedIso?.let(onSave) }) {
                Text(stringResource(R.string.save))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    ) {
        DatePicker(state = pickerState, title = { Text(stringResource(R.string.setup_title), Modifier.padding(start = 24.dp, top = 16.dp)) })
    }
}

@Composable
internal fun Footnote(@StringRes text: Int) {
    Text(
        stringResource(text),
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 8.dp),
    )
}

/** Android 13+: the per-app language page; older versions: the system language list. */
private fun openLanguageSettings(context: android.content.Context) {
    val intent = if (android.os.Build.VERSION.SDK_INT >= 33) {
        android.content.Intent(android.provider.Settings.ACTION_APP_LOCALE_SETTINGS)
            .setData(android.net.Uri.fromParts("package", context.packageName, null))
    } else {
        android.content.Intent(android.provider.Settings.ACTION_LOCALE_SETTINGS)
    }
    runCatching { context.startActivity(intent) }
}

@Composable
private fun EditNameDialog(current: String, onDismiss: () -> Unit, onSave: (String) -> Unit) {
    var name by rememberSaveable { mutableStateOf(current) }
    val trimmed = name.trim()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.edit_name_title)) },
        text = {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(50) },
                label = { Text(stringResource(R.string.display_name)) },
                supportingText = { Text("${name.length}/50") },
                singleLine = true,
            )
        },
        confirmButton = {
            TextButton(enabled = trimmed.isNotEmpty() && trimmed != current, onClick = { onSave(trimmed) }) {
                Text(stringResource(R.string.save))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun TimeZoneDialog(current: String, onDismiss: () -> Unit, onPick: (String) -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    val all = remember { java.time.ZoneId.getAvailableZoneIds().filter { '/' in it && !it.startsWith("Etc/") }.sorted() }
    val shown = remember(query) {
        val q = query.trim().replace(' ', '_')
        if (q.isEmpty()) all else all.filter { it.contains(q, ignoreCase = true) }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.shared_timezone)) },
        text = {
            Column {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    label = { Text(stringResource(R.string.search_cities)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                LazyColumn(Modifier.heightIn(max = 360.dp).padding(top = 8.dp)) {
                    items(shown, key = { it }) { zone ->
                        ListItem(
                            trailingContent = if (zone == current) {
                                { Icon(OurverseIcons.Check, contentDescription = null) }
                            } else null,
                            modifier = Modifier.selectable(selected = zone == current, role = Role.RadioButton) { onPick(zone) },
                        ) { Text(zone.replace('_', ' ')) }
                    }
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

/** SET-01: spell out every consequence and require an explicit acknowledgement before deleting. */
@Composable
private fun DeleteAccountDialog(partnerName: String, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    var understood by rememberSaveable { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.delete_account)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.delete_what_happens), style = MaterialTheme.typography.titleSmall)
                listOf(
                    stringResource(R.string.delete_c1, partnerName),
                    stringResource(R.string.delete_c2),
                    stringResource(R.string.delete_c3, partnerName),
                    stringResource(R.string.delete_c4),
                    stringResource(R.string.delete_c5),
                ).forEach { Text("• $it", style = MaterialTheme.typography.bodyMedium) }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().toggleable(
                        value = understood,
                        role = Role.Checkbox,
                        onValueChange = { understood = it },
                    ),
                ) {
                    Checkbox(checked = understood, onCheckedChange = null)
                    Text(stringResource(R.string.delete_understand), Modifier.padding(start = 8.dp))
                }
            }
        },
        confirmButton = {
            TextButton(enabled = understood, onClick = onConfirm) {
                Text(stringResource(R.string.delete_forever), color = MaterialTheme.colorScheme.error)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun SectionLabel(@StringRes text: Int) {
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

@Preview
@Composable
private fun HomePreview() {
    OurverseTheme(dark = true) { HomeContent(LoveCounterFacade().summary("2023-07-10", "Asia/Ho_Chi_Minh"), "M", "A") }
}
