package app.ourverse.android.ui

import android.Manifest
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemColors
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import app.ourverse.android.R
import app.ourverse.android.reminder.DailyReminderScheduler
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** P1 daily reminder (D-014): on/off and time, stored on this device only. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ReminderSection(chrome: AppChrome, rowColors: ListItemColors) {
    val context = LocalContext.current
    val reminder = chrome.reminder
    var canNotify by remember { mutableStateOf(DailyReminderScheduler.canNotify(context)) }
    var pickingTime by remember { mutableStateOf(false) }
    // The user may change notification access in system settings while we are in the background.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { canNotify = DailyReminderScheduler.canNotify(context) }
    val askPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        canNotify = DailyReminderScheduler.canNotify(context)
        if (granted) chrome.setReminder(reminder.copy(enabled = true))
    }
    val blocked = reminder.enabled && !canNotify

    SectionLabel(R.string.reminder_section)
    Card(shape = RoundedCornerShape(24.dp)) {
        ListItem(
            trailingContent = { Switch(checked = reminder.enabled, onCheckedChange = null) },
            colors = rowColors,
            modifier = Modifier.testTag("reminder.toggle").toggleable(
                value = reminder.enabled,
                role = Role.Switch,
                onValueChange = { on ->
                    if (on && Build.VERSION.SDK_INT >= 33 && !canNotify) {
                        askPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
                    } else {
                        chrome.setReminder(reminder.copy(enabled = on))
                    }
                },
            ),
        ) { Text(stringResource(R.string.reminder_daily)) }
        if (reminder.enabled) {
            HorizontalDivider()
            ListItem(
                trailingContent = {
                    Text(LocalTime.of(reminder.hour, reminder.minute).format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)))
                },
                colors = rowColors,
                modifier = Modifier.testTag("reminder.time").clickable { pickingTime = true },
            ) { Text(stringResource(R.string.reminder_time)) }
        }
        if (blocked) {
            HorizontalDivider()
            ListItem(
                colors = rowColors,
                modifier = Modifier.clickable {
                    runCatching {
                        context.startActivity(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName),
                        )
                    }
                },
            ) { Text(stringResource(R.string.reminder_open_settings), color = MaterialTheme.colorScheme.primary) }
        }
    }
    Footnote(if (blocked) R.string.reminder_blocked else R.string.reminder_footer)

    if (pickingTime) {
        val picker = rememberTimePickerState(reminder.hour, reminder.minute, android.text.format.DateFormat.is24HourFormat(context))
        AlertDialog(
            onDismissRequest = { pickingTime = false },
            title = { Text(stringResource(R.string.reminder_time)) },
            text = { TimePicker(picker) },
            confirmButton = {
                TextButton(onClick = {
                    chrome.setReminder(reminder.copy(hour = picker.hour, minute = picker.minute))
                    pickingTime = false
                }) { Text(stringResource(R.string.save)) }
            },
            dismissButton = { TextButton(onClick = { pickingTime = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}
