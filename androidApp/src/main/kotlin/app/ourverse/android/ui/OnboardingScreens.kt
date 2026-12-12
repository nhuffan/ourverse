package app.ourverse.android.ui

import android.content.Intent
import android.text.format.DateUtils
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.OutlinedSecureTextField
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.ourverse.android.R
import app.ourverse.shared.domain.model.ProfileRules
import app.ourverse.shared.presentation.AppController
import app.ourverse.shared.presentation.AppUiState
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset

// ---- AUTH-01 (email + password — D-007)

@Composable
fun SignInScreen(state: AppUiState, controller: AppController) {
    var signUp by rememberSaveable { mutableStateOf(false) }
    var email by rememberSaveable { mutableStateOf("") }
    val passwordState = rememberTextFieldState()
    val password = passwordState.text.toString()
    val submit = { if (signUp) controller.signUp(email, password) else controller.signIn(email, password) }
    OnboardingScaffold(
        title = stringResource(R.string.app_name),
        subtitle = stringResource(R.string.tagline),
        actions = {
            PrimaryAction(
                stringResource(if (signUp) R.string.create_account else R.string.sign_in),
                busy = state.busy,
                enabled = email.isNotBlank() && password.isNotEmpty(),
                modifier = Modifier.testTag("auth.submit"),
                onClick = submit,
            )
            Text(
                stringResource(R.string.signin_footer),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
        },
    ) {
        MiniOrbit(modifier = Modifier.padding(vertical = 12.dp))
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
            listOf(false to R.string.sign_in, true to R.string.create_account).forEachIndexed { i, (isSignUp, label) ->
                SegmentedButton(
                    selected = signUp == isSignUp,
                    onClick = { signUp = isSignUp; controller.dismissError() },
                    shape = SegmentedButtonDefaults.itemShape(i, 2),
                ) { Text(stringResource(label)) }
            }
        }
        OutlinedTextField(
            value = email,
            onValueChange = { email = it },
            label = { Text(stringResource(R.string.email_label)) },
            singleLine = true,
            shape = RoundedCornerShape(16.dp),
            keyboardOptions = KeyboardOptions(
                keyboardType = KeyboardType.Email,
                autoCorrectEnabled = false,
                capitalization = KeyboardCapitalization.None,
                imeAction = ImeAction.Next,
            ),
            modifier = Modifier.fillMaxWidth().testTag("auth.email"),
        )
        OutlinedSecureTextField(
            state = passwordState,
            label = { Text(stringResource(if (signUp) R.string.password_new else R.string.password)) },
            shape = RoundedCornerShape(16.dp),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go),
            onKeyboardAction = { submit() },
            modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("auth.password"),
        )
        state.error?.let { ErrorBanner(it, controller::dismissError, Modifier.padding(top = 12.dp)) }
    }
}

// ---- AUTH-02

@Composable
fun ProfileScreen(state: AppUiState, controller: AppController) {
    var name by rememberSaveable { mutableStateOf("") }
    val trimmed = name.trim()
    OnboardingScaffold(
        title = stringResource(R.string.profile_title),
        subtitle = stringResource(R.string.profile_subtitle),
        onSignOut = controller::signOut,
        actions = {
            PrimaryAction(stringResource(R.string.continue_action), busy = state.busy, enabled = trimmed.isNotEmpty()) {
                controller.saveProfile(name)
            }
        },
    ) {
        Box(Modifier.fillMaxWidth().padding(vertical = 18.dp), contentAlignment = Alignment.Center) {
            Avatar(trimmed.take(1).uppercase(), listOf(Color(0xFF5AC8FA), Color(0xFF3A6DF0)), 112)
        }
        OutlinedTextField(
            value = name,
            onValueChange = { name = it },
            label = { Text(stringResource(R.string.display_name)) },
            supportingText = { Text("${trimmed.length}/${ProfileRules.MAX_NAME}") },
            isError = trimmed.length > ProfileRules.MAX_NAME,
            singleLine = true,
            shape = RoundedCornerShape(16.dp),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Done),
            modifier = Modifier.fillMaxWidth(),
        )
        state.error?.let { ErrorBanner(it, controller::dismissError, Modifier.padding(top = 4.dp)) }
    }
}

// ---- PAIR-01

@Composable
fun PairScreen(state: AppUiState, controller: AppController) {
    var joining by rememberSaveable { mutableStateOf(false) }
    var code by rememberSaveable { mutableStateOf("") }
    OnboardingScaffold(
        title = stringResource(R.string.pair_title),
        subtitle = stringResource(R.string.pair_subtitle),
        onSignOut = controller::signOut,
        actions = {
            if (joining) {
                PrimaryAction(stringResource(R.string.join), busy = state.busy, enabled = code.length >= 6) {
                    controller.joinSpace(code)
                }
            } else {
                PrimaryAction(stringResource(R.string.create_space), busy = state.busy, onClick = controller::createSpace)
            }
            Text(
                stringResource(R.string.invite_rules),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            PairOption(!joining, OurverseIcons.Sparkle, R.string.pair_create_title, R.string.pair_create_detail) { joining = false }
            PairOption(joining, OurverseIcons.People, R.string.pair_join_title, R.string.pair_join_detail) { joining = true }
            if (joining) {
                OutlinedTextField(
                    value = code,
                    onValueChange = { code = it.uppercase().take(9) },
                    label = { Text(stringResource(R.string.invite_code)) },
                    singleLine = true,
                    shape = RoundedCornerShape(16.dp),
                    textStyle = MaterialTheme.typography.titleLarge.copy(fontFamily = FontFamily.Monospace),
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.Characters,
                        autoCorrectEnabled = false,
                        keyboardType = KeyboardType.Ascii,
                        imeAction = ImeAction.Go,
                    ),
                    keyboardActions = KeyboardActions(onGo = { controller.joinSpace(code) }),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            state.error?.let { ErrorBanner(it, controller::dismissError) }
        }
    }
}

@Composable
private fun PairOption(selected: Boolean, icon: androidx.compose.ui.graphics.vector.ImageVector, title: Int, detail: Int, onClick: () -> Unit) {
    Surface(
        shape = RoundedCornerShape(24.dp),
        color = if (selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainer,
        border = if (selected) BorderStroke(1.5.dp, MaterialTheme.colorScheme.primary) else null,
        modifier = Modifier.fillMaxWidth().selectable(selected = selected, role = Role.RadioButton, onClick = onClick),
    ) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.tertiaryContainer) {
                Icon(icon, null, tint = MaterialTheme.colorScheme.onTertiaryContainer, modifier = Modifier.padding(10.dp).size(22.dp))
            }
            Column(Modifier.padding(start = 14.dp)) {
                Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
                Text(stringResource(detail), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
fun InviteScreen(state: AppUiState, controller: AppController) {
    val context = LocalContext.current
    var confirmCancel by remember { mutableStateOf(false) }
    val code = state.inviteCode
    val shareText = code?.let { stringResource(R.string.invite_share_text, it) }
    OnboardingScaffold(
        title = stringResource(R.string.invite_title),
        subtitle = stringResource(R.string.invite_subtitle),
        onSignOut = controller::signOut,
        actions = {
            if (shareText != null) {
                PrimaryAction(stringResource(R.string.share_code), busy = false) {
                    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, shareText)
                    context.startActivity(Intent.createChooser(send, null))
                }
            }
            FilledTonalButton(
                onClick = controller::rotateInvite,
                enabled = !state.busy,
                shape = RoundedCornerShape(28.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Icon(OurverseIcons.Refresh, null, Modifier.size(18.dp))
                Text(stringResource(R.string.new_code), Modifier.padding(start = 8.dp))
            }
            Row(Modifier.fillMaxWidth()) {
                TextButton(onClick = controller::refresh) { Text(stringResource(R.string.check_again)) }
                Box(Modifier.weight(1f))
                TextButton(onClick = { confirmCancel = true }) {
                    Text(stringResource(R.string.cancel_space), color = MaterialTheme.colorScheme.error)
                }
            }
        },
    ) {
        MiniOrbit(paired = false)
        if (code != null) {
            val spoken = code.toList().joinToString(" ")
            val label = stringResource(R.string.invite_code)
            Row(
                Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "$label $spoken" },
                horizontalArrangement = Arrangement.Center,
            ) {
                code.forEachIndexed { i, ch ->
                    if (i == 3) Box(Modifier.width(10.dp))
                    Surface(
                        shape = RoundedCornerShape(12.dp),
                        color = MaterialTheme.colorScheme.surfaceContainerHigh,
                        modifier = Modifier.padding(horizontal = 3.dp),
                    ) {
                        Text(
                            ch.toString(),
                            style = MaterialTheme.typography.headlineMedium,
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        )
                    }
                }
            }
        } else {
            Text(
                stringResource(R.string.invite_hidden),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        state.inviteExpiresAtIso?.let(::parseInstant)?.let { expires ->
            val relative = DateUtils.getRelativeTimeSpanString(expires.toEpochMilli(), System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS)
            Row(
                Modifier.fillMaxWidth().padding(top = 12.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(OurverseIcons.Clock, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(
                    stringResource(R.string.invite_expires, relative),
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(start = 6.dp),
                )
            }
        }
        state.error?.let { ErrorBanner(it, controller::dismissError, Modifier.padding(top = 12.dp)) }
    }
    if (confirmCancel) {
        AlertDialog(
            onDismissRequest = { confirmCancel = false },
            title = { Text(stringResource(R.string.cancel_space_title)) },
            text = { Text(stringResource(R.string.cancel_space_body)) },
            confirmButton = {
                TextButton(onClick = { confirmCancel = false; controller.disconnect() }) {
                    Text(stringResource(R.string.cancel_space), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmCancel = false }) { Text(stringResource(R.string.keep)) } },
        )
    }
}

// ---- LOVE-01

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RelationshipSetupScreen(state: AppUiState, controller: AppController) {
    val todayUtcMillis = remember { LocalDate.now().atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }
    val dateState = rememberDatePickerState(
        initialSelectedDateMillis = todayUtcMillis,
        selectableDates = object : SelectableDates {
            // DatePicker works in UTC midnights; block anything after the device's local today.
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= todayUtcMillis
            override fun isSelectableYear(year: Int) = year <= LocalDate.now().year
        },
    )
    var zone by rememberSaveable { mutableStateOf(ZoneId.systemDefault().id) }
    OnboardingScaffold(
        title = stringResource(R.string.setup_title),
        subtitle = stringResource(R.string.setup_subtitle),
        onSignOut = controller::signOut,
        actions = {
            PrimaryAction(stringResource(R.string.start_counting), busy = state.busy, enabled = dateState.selectedDateMillis != null) {
                val iso = Instant.ofEpochMilli(dateState.selectedDateMillis!!).atZone(ZoneOffset.UTC).toLocalDate().toString()
                controller.saveRelationship(iso, zone)
            }
        },
    ) {
        Surface(shape = RoundedCornerShape(28.dp), color = MaterialTheme.colorScheme.surfaceContainer) {
            DatePicker(state = dateState, title = null, headline = null, showModeToggle = false)
        }
        TimeZonePicker(zone, onChange = { zone = it }, modifier = Modifier.padding(top = 12.dp))
        state.partner?.let {
            Text(
                stringResource(R.string.with_partner, it.displayName),
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 4.dp),
            )
        }
        state.error?.let { ErrorBanner(it, controller::dismissError, Modifier.padding(top = 8.dp)) }
    }
}

@Composable
private fun TimeZonePicker(current: String, onChange: (String) -> Unit, modifier: Modifier = Modifier) {
    var open by remember { mutableStateOf(false) }
    val zones = remember(current) { (listOf(current) + COMMON_ZONES).distinct() }
    Column(modifier) {
        Text(stringResource(R.string.shared_timezone), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Box {
            OutlinedButton(onClick = { open = true }, shape = RoundedCornerShape(16.dp)) { Text(current) }
            DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                zones.forEach { z -> DropdownMenuItem(text = { Text(z) }, onClick = { open = false; onChange(z) }) }
            }
        }
    }
}

private val COMMON_ZONES = listOf(
    "Asia/Ho_Chi_Minh", "Asia/Bangkok", "Asia/Singapore", "Asia/Tokyo", "Asia/Seoul",
    "Australia/Sydney", "Europe/London", "Europe/Paris", "America/New_York", "America/Los_Angeles", "UTC",
)

@Composable
fun Avatar(initial: String, colors: List<Color>, sizeDp: Int, modifier: Modifier = Modifier) {
    Box(
        modifier.size(sizeDp.dp).background(Brush.linearGradient(colors), CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Text(initial, color = Color.White, fontWeight = FontWeight.Bold, fontSize = (sizeDp * 0.4f).sp)
    }
}

internal fun parseInstant(iso: String): Instant? =
    runCatching { OffsetDateTime.parse(iso).toInstant() }.getOrNull() ?: runCatching { Instant.parse(iso) }.getOrNull()
