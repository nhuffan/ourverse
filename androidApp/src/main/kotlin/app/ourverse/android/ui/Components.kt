package app.ourverse.android.ui

import androidx.annotation.StringRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.ourverse.android.R
import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode

/** Full-screen onboarding step: optional back/overflow row, title, content, bottom actions (IME aware). */
@Composable
fun OnboardingScaffold(
    title: String,
    subtitle: String? = null,
    onBack: (() -> Unit)? = null,
    onSignOut: (() -> Unit)? = null,
    actions: @Composable ColumnScope.() -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(color = MaterialTheme.colorScheme.background, modifier = Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxSize().background(skyBrush()).safeDrawingPadding().imePadding()
                .padding(horizontal = 22.dp, vertical = 12.dp),
        ) {
            if (onBack != null || onSignOut != null) {
                Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (onBack != null) {
                        FilledTonalIconButton(onClick = onBack) {
                            Icon(OurverseIcons.Back, contentDescription = stringResource(R.string.back))
                        }
                    }
                    Spacer(Modifier.weight(1f))
                    if (onSignOut != null) OverflowSignOut(onSignOut)
                }
            }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
                Text(title, style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.Bold)
                if (subtitle != null) {
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodyLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
                Spacer(Modifier.height(20.dp))
                content()
            }
            Column(Modifier.fillMaxWidth().padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                actions()
            }
        }
    }
}

@Composable
private fun OverflowSignOut(onSignOut: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }) {
            Icon(OurverseIcons.More, contentDescription = stringResource(R.string.more_options))
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(
                text = { Text(stringResource(R.string.sign_out), color = MaterialTheme.colorScheme.error) },
                onClick = { open = false; onSignOut() },
            )
        }
    }
}

/** Primary full-width action with an inline busy indicator (prevents double submit). */
@Composable
fun PrimaryAction(
    text: String,
    busy: Boolean,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    Button(
        onClick = onClick,
        enabled = enabled && !busy,
        shape = RoundedCornerShape(28.dp),
        modifier = modifier.fillMaxWidth().height(56.dp),
    ) {
        if (busy) {
            CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            Spacer(Modifier.size(10.dp))
        }
        Text(text, style = MaterialTheme.typography.titleMedium)
    }
}

@Composable
fun ErrorBanner(error: AppError, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    Surface(
        color = MaterialTheme.colorScheme.errorContainer,
        contentColor = MaterialTheme.colorScheme.onErrorContainer,
        shape = RoundedCornerShape(16.dp),
        modifier = modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite },
    ) {
        Row(Modifier.padding(start = 14.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(OurverseIcons.Alert, contentDescription = null, modifier = Modifier.size(20.dp))
            Text(
                stringResource(errorMessage(error)),
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.weight(1f).padding(horizontal = 10.dp),
            )
            IconButton(onClick = onDismiss) {
                Icon(OurverseIcons.Close, contentDescription = stringResource(R.string.dismiss), modifier = Modifier.size(18.dp))
            }
        }
    }
}

/** User-facing text for typed errors. Server text is never shown verbatim. Mirrors iOS `ErrorText`. */
@StringRes
fun errorMessage(error: AppError): Int = when (error.code) {
    ErrorCode.INVALID_INPUT -> when (error.detail) {
        "EMAIL_INVALID" -> R.string.err_email
        "CREDENTIALS" -> R.string.err_credentials
        "EMAIL_TAKEN" -> R.string.err_email_taken
        "PASSWORD_SHORT" -> R.string.err_password_short
        "PASSWORD_WEAK" -> R.string.err_password_weak
        "DISPLAY_NAME_LENGTH" -> R.string.err_name
        "FUTURE_DATE" -> R.string.err_future_date
        "TIMEZONE" -> R.string.err_timezone
        "DATE" -> R.string.err_date
        "TITLE_LENGTH" -> R.string.err_title_length
        "CONTENT_LENGTH" -> R.string.err_content_length
        "EMPTY_ENTRY" -> R.string.err_empty_entry
        "TOO_MANY_MEDIA" -> R.string.err_too_many_media
        "MEDIA_SIZE", "MEDIA_TYPE", "MEDIA_DIMENSIONS" -> R.string.err_media_invalid
        "PHOTO_FILE_MISSING" -> R.string.err_photo_missing
        "AVATAR_TYPE", "AVATAR_INVALID", "AVATAR_MISSING", "AVATAR_EXPIRED" -> R.string.err_avatar_invalid
        "ANSWER_LENGTH" -> R.string.err_answer_length
        else -> R.string.err_unknown
    }
    ErrorCode.INVITE_INVALID -> R.string.err_invite_invalid
    ErrorCode.INVITE_EXPIRED -> R.string.err_invite_expired
    ErrorCode.COUPLE_FULL -> R.string.err_couple_full
    ErrorCode.ALREADY_PAIRED -> R.string.err_already_paired
    ErrorCode.CONFLICT -> when (error.detail) {
        "DELETED" -> R.string.err_deleted
        "VERSION" -> R.string.err_answer_version
        else -> R.string.err_conflict
    }
    ErrorCode.QUESTION_LOCKED -> R.string.err_question_locked
    ErrorCode.RATE_LIMITED -> R.string.err_rate_limited
    ErrorCode.NETWORK -> R.string.err_network
    ErrorCode.FORBIDDEN -> if (error.detail == "SETUP_REQUIRED") R.string.err_setup_required else R.string.err_forbidden
    else -> R.string.err_unknown
}

/** Concept C background: soft violet → rose wash, quieter in dark mode. */
@Composable
fun skyBrush(): Brush {
    val bg = MaterialTheme.colorScheme.background
    return Brush.verticalGradient(
        0f to MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.55f),
        0.55f to bg,
        1f to MaterialTheme.colorScheme.tertiaryContainer.copy(alpha = 0.35f),
    )
}

/** Two stars on a tilted orbit; the second star is a dashed placeholder until paired. */
@Composable
fun MiniOrbit(modifier: Modifier = Modifier, paired: Boolean = true) {
    val line = MaterialTheme.colorScheme.outlineVariant
    val blue = Color(0xFF5AC8FA)
    val pink = Color(0xFFFF5E8A)
    Canvas(modifier.fillMaxWidth().height(150.dp)) {
        val w = size.width * 0.5f
        val h = size.height * 0.36f
        val c = center
        rotate(-24f, c) {
            drawOval(line, topLeft = Offset(c.x - w / 2, c.y - h / 2), size = Size(w, h), style = Stroke(1.5.dp.toPx()))
            val a = Offset(c.x - w / 2, c.y)
            val b = Offset(c.x + w / 2, c.y)
            drawCircle(Brush.radialGradient(listOf(Color.White, blue, Color.Transparent), a, 20.dp.toPx()), 20.dp.toPx(), a)
            if (paired) {
                drawCircle(Brush.radialGradient(listOf(Color.White, pink, Color.Transparent), b, 20.dp.toPx()), 20.dp.toPx(), b)
            } else {
                drawCircle(line, 8.dp.toPx(), b, style = Stroke(1.5.dp.toPx()))
            }
        }
    }
}
