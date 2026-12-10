package app.ourverse.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.ourverse.android.R
import app.ourverse.shared.domain.question.DailyQuestion
import app.ourverse.shared.domain.question.QuestionRules
import app.ourverse.shared.domain.question.QuestionStatus
import app.ourverse.shared.presentation.QuestionController
import app.ourverse.shared.presentation.QuestionUiState

// Q-01/02/03: today's question, private until both answered, then revealed and locked. Earlier days live
// in history; a missed day can still be answered from its detail screen.

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QuestionsScreen(controller: QuestionController, partnerName: String?, onOpen: (String) -> Unit) {
    val q by controller.state.collectAsStateWithLifecycle()
    val partner = partnerName ?: stringResource(R.string.partner_fallback)
    PullToRefreshBox(isRefreshing = q.refreshing, onRefresh = controller::refresh, modifier = Modifier.fillMaxSize()) {
        LazyColumn(
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            q.error?.let { error -> item(key = "error") { ErrorBanner(error, controller::dismissError) } }
            val today = q.today
            when {
                today != null -> item(key = "today-" + today.id) { QuestionCard(today, q, controller, partner, highlight = true) }
                q.loading || q.refreshing -> item(key = "loading") {
                    Box(Modifier.fillMaxWidth().padding(top = 80.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                else -> item(key = "empty") {
                    Text(
                        stringResource(R.string.q_unavailable),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.fillMaxWidth().padding(top = 60.dp),
                    )
                }
            }
            val history = q.history
            if (history.isNotEmpty()) {
                item(key = "history-title") {
                    Text(stringResource(R.string.q_history), style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 8.dp, start = 4.dp))
                }
                items(history, key = { it.id }) { day ->
                    HistoryRow(day, q, partner) { onOpen(day.id) }
                    if (day.id == history.last().id) LaunchedEffect(day.id) { controller.loadMore() }
                }
            }
            if (q.loadingMore) item(key = "more") {
                Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            }
            if (q.stale) item(key = "stale") {
                Text(
                    stringResource(R.string.stale_data),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.fillMaxWidth().padding(8.dp),
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QuestionDetailScreen(controller: QuestionController, questionId: String, partnerName: String?, onBack: () -> Unit) {
    val q by controller.state.collectAsStateWithLifecycle()
    val partner = partnerName ?: stringResource(R.string.partner_fallback)
    androidx.activity.compose.BackHandler(onBack = onBack)
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.tab_questions)) },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(OurverseIcons.Close, contentDescription = stringResource(R.string.back)) }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
            q.error?.let { error -> item(key = "error") { ErrorBanner(error, controller::dismissError) } }
            val day = q.day(questionId)
            if (day != null) {
                item(key = day.id) { QuestionCard(day, q, controller, partner, highlight = false) }
            } else {
                item(key = "missing") { Text(stringResource(R.string.q_missing), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            }
        }
    }
}

@Composable
private fun QuestionCard(question: DailyQuestion, q: QuestionUiState, controller: QuestionController, partner: String, highlight: Boolean) {
    // Keyed by id so another day's text never leaks into this editor.
    var text by rememberSaveable(question.id) { mutableStateOf("") }
    var editing by rememberSaveable(question.id) { mutableStateOf(false) }
    // A saved answer (new version) or a reveal ends editing.
    LaunchedEffect(question.myAnswer?.version, question.revealed) { editing = false }
    val submitting = q.isSubmitting(question.id)

    Card(
        shape = RoundedCornerShape(24.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (highlight) stringResource(R.string.q_today) else shortDate(question.localDateIso),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.weight(1f),
                )
                StatusChip(question.status, partner)
            }
            Text(q.prompt(question), style = MaterialTheme.typography.titleLarge)

            val mine = question.myAnswer
            when {
                question.revealed -> {
                    AnswerBubble(stringResource(R.string.diary_you), mine?.body.orEmpty(), MaterialTheme.colorScheme.secondaryContainer)
                    AnswerBubble(partner, question.partnerAnswer?.body.orEmpty(), MaterialTheme.colorScheme.tertiaryContainer)
                    Text(stringResource(R.string.q_locked_note), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                mine != null && !editing -> {
                    AnswerBubble(stringResource(R.string.diary_you), mine.body, MaterialTheme.colorScheme.secondaryContainer)
                    Text(stringResource(R.string.q_waiting_note, partner), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    OutlinedButton(onClick = { text = mine.body; editing = true }, modifier = Modifier.fillMaxWidth()) {
                        Text(stringResource(R.string.q_edit))
                    }
                }
                else -> {
                    if (question.partnerAnswered) {
                        Text(stringResource(R.string.q_partner_answered_note, partner), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    val max = QuestionRules.MAX_ANSWER
                    OutlinedTextField(
                        value = text,
                        onValueChange = { text = it },
                        placeholder = { Text(stringResource(R.string.q_placeholder)) },
                        minLines = 4,
                        maxLines = 10,
                        isError = text.length > max,
                        supportingText = { Text("${text.length}/$max") },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    PrimaryAction(
                        stringResource(if (mine == null) R.string.q_send else R.string.q_save),
                        busy = submitting,
                        enabled = text.isNotBlank() && text.length <= max,
                    ) { controller.submit(question.id, text) }
                    if (editing) {
                        TextButton(onClick = { editing = false }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(R.string.cancel)) }
                    }
                }
            }
        }
    }
}

@Composable
private fun AnswerBubble(author: String, body: String, color: Color) {
    Column(
        Modifier.fillMaxWidth().background(color, RoundedCornerShape(16.dp)).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(author, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        SelectionContainer { Text(body, style = MaterialTheme.typography.bodyLarge) }
    }
}

@Composable
private fun StatusChip(status: QuestionStatus, partner: String) {
    val (label, color) = when (status) {
        QuestionStatus.Revealed -> stringResource(R.string.q_status_revealed) to Color(0xFF2E9E5B)
        QuestionStatus.WaitingPartner -> stringResource(R.string.q_status_waiting, partner) to MaterialTheme.colorScheme.onSurfaceVariant
        QuestionStatus.PartnerAnswered -> stringResource(R.string.q_status_partner, partner) to MaterialTheme.colorScheme.primary
        QuestionStatus.Open -> stringResource(R.string.q_status_open) to MaterialTheme.colorScheme.onSurfaceVariant
    }
    Text(
        label,
        style = MaterialTheme.typography.labelSmall,
        color = color,
        modifier = Modifier.background(color.copy(alpha = 0.14f), RoundedCornerShape(50)).padding(horizontal = 9.dp, vertical = 4.dp),
    )
}

@Composable
private fun HistoryRow(day: DailyQuestion, q: QuestionUiState, partner: String, onClick: () -> Unit) {
    Card(
        shape = RoundedCornerShape(18.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
    ) {
        Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(shortDate(day.localDateIso), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(q.prompt(day), style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                StatusChip(day.status, partner)
            }
            Icon(OurverseIcons.Chevron, contentDescription = null, tint = MaterialTheme.colorScheme.outline, modifier = Modifier.size(18.dp))
        }
    }
}

/** Home summary of today's question (spec §3). */
@Composable
fun TodayQuestionCard(controller: QuestionController, partnerName: String?, onOpen: () -> Unit) {
    val q by controller.state.collectAsStateWithLifecycle()
    val today = q.today
    Card(
        shape = RoundedCornerShape(24.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
        modifier = Modifier.fillMaxWidth().clickable(onClick = onOpen),
    ) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(OurverseIcons.Question, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.width(36.dp))
            Column(Modifier.weight(1f).padding(start = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(stringResource(R.string.q_today), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (today != null) {
                    Text(q.prompt(today), style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    StatusChip(today.status, partnerName ?: stringResource(R.string.partner_fallback))
                } else {
                    Text(stringResource(R.string.q_open_cta), style = MaterialTheme.typography.titleSmall)
                }
            }
            Icon(OurverseIcons.Chevron, contentDescription = null, tint = MaterialTheme.colorScheme.outline, modifier = Modifier.size(18.dp))
        }
    }
}
