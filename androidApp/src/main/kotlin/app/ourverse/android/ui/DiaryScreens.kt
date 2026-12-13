package app.ourverse.android.ui

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.ourverse.android.R
import app.ourverse.android.diary.PhotoProcessor
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.domain.diary.DiaryAuthorFilter
import app.ourverse.shared.domain.diary.DiaryDraft
import app.ourverse.shared.domain.diary.DiaryEntry
import app.ourverse.shared.domain.diary.DiaryFilter
import app.ourverse.shared.domain.diary.DiaryRules
import app.ourverse.shared.domain.diary.DraftPhoto
import app.ourverse.shared.domain.diary.DraftStatus
import app.ourverse.shared.domain.diary.LocalPhoto
import app.ourverse.shared.presentation.DiaryController
import app.ourverse.shared.presentation.DiaryUiState
import coil3.compose.AsyncImage
import coil3.compose.SubcomposeAsyncImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

/** Diary dependencies handed down from the Activity (shared controller + draft photo folder). */
class DiaryDeps(val controller: DiaryController, val draftDirectory: File)

// ---------------------------------------------------------------------------------------------
// Timeline (DIA-01/03)
// ---------------------------------------------------------------------------------------------

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DiaryListScreen(deps: DiaryDeps, partnerName: String?, onOpenEntry: (String) -> Unit, onOpenDraft: (String) -> Unit) {
    val d by deps.controller.state.collectAsStateWithLifecycle()
    val newDraft = { onOpenDraft(deps.controller.newDraft()) }
    Box(Modifier.fillMaxSize()) {
        PullToRefreshBox(isRefreshing = d.refreshing, onRefresh = deps.controller::refresh, modifier = Modifier.fillMaxSize()) {
            LazyColumn(
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 96.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                d.error?.let { error -> item(key = "error") { ErrorBanner(error, deps.controller::dismissError) } }
                if (d.drafts.isNotEmpty()) {
                    item(key = "drafts-title") { ListTitle(R.string.diary_drafts) }
                    items(d.drafts, key = { "draft-" + it.id }) { draft -> DraftRow(draft) { onOpenDraft(draft.id) } }
                    item(key = "entries-title") { ListTitle(R.string.diary_entries) }
                }
                when {
                    d.loading && d.entries.isEmpty() -> item(key = "loading") {
                        Box(Modifier.fillMaxWidth().padding(top = 80.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                    }
                    d.entries.isEmpty() -> item(key = "empty") { EmptyDiary(newDraft) }
                    else -> {
                        item(key = "filters") { FilterBar(d.filter, partnerName, deps.controller::setFilter) }
                        val visible = d.visibleEntries
                        if (visible.isEmpty() && !d.loadingMore) item(key = "no-match") {
                            NoMatches { deps.controller.setFilter(DiaryFilter()) }
                        }
                        items(visible, key = { it.id }) { entry ->
                            EntryCard(entry, d, deps.controller, partnerName) { onOpenEntry(entry.id) }
                            if (entry.id == visible.last().id) LaunchedEffect(entry.id) { deps.controller.loadMore() }
                        }
                    }
                }
                if (d.loadingMore) item(key = "more") {
                    Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                if (d.stale) item(key = "stale") {
                    Text(
                        stringResource(R.string.stale_data),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.fillMaxWidth().padding(8.dp),
                    )
                }
            }
        }
        FloatingActionButton(onClick = newDraft, modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp)) {
            Icon(OurverseIcons.Pencil, contentDescription = stringResource(R.string.diary_new))
        }
    }
}

/** P1 filters (D-013): who wrote it, with photos, with a heart. Author chips are mutually exclusive. */
@Composable
private fun FilterBar(filter: DiaryFilter, partnerName: String?, onChange: (DiaryFilter) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Chip(filter.author == DiaryAuthorFilter.Mine, stringResource(R.string.filter_mine), "mine") {
            onChange(filter.copy(author = if (filter.author == DiaryAuthorFilter.Mine) DiaryAuthorFilter.All else DiaryAuthorFilter.Mine))
        }
        Chip(
            filter.author == DiaryAuthorFilter.Partner,
            stringResource(R.string.filter_partner, partnerName ?: stringResource(R.string.partner_fallback)),
            "partner",
        ) {
            onChange(filter.copy(author = if (filter.author == DiaryAuthorFilter.Partner) DiaryAuthorFilter.All else DiaryAuthorFilter.Partner))
        }
        Chip(filter.withPhotos, stringResource(R.string.filter_photos), "photos") { onChange(filter.copy(withPhotos = !filter.withPhotos)) }
        Chip(filter.hearted, stringResource(R.string.filter_hearted), "hearted") { onChange(filter.copy(hearted = !filter.hearted)) }
    }
}

@Composable
private fun Chip(selected: Boolean, label: String, tag: String, onClick: () -> Unit) {
    val haptics = LocalHapticFeedback.current
    FilterChip(
        selected = selected,
        onClick = { haptics.performHapticFeedback(HapticFeedbackType.SegmentTick); onClick() },
        label = { Text(label, maxLines = 1) },
        shape = CircleShape,
        modifier = Modifier.testTag("diary.filter.$tag"),
    )
}

@Composable
private fun NoMatches(onClear: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(top = 40.dp, start = 24.dp, end = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(stringResource(R.string.filter_no_match), style = MaterialTheme.typography.titleMedium)
        TextButton(onClick = onClear, modifier = Modifier.testTag("diary.filter.clear")) { Text(stringResource(R.string.filter_clear)) }
    }
}

@Composable
private fun ListTitle(text: Int) {
    Text(stringResource(text), style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 4.dp, start = 4.dp))
}

@Composable
private fun EmptyDiary(onStart: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(top = 60.dp, start = 24.dp, end = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(OurverseIcons.Book, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(44.dp))
        Text(stringResource(R.string.diary_empty_title), style = MaterialTheme.typography.titleLarge)
        Text(stringResource(R.string.diary_empty_body), color = MaterialTheme.colorScheme.onSurfaceVariant)
        PrimaryAction(stringResource(R.string.diary_first), busy = false, onClick = onStart)
    }
}

@Composable
private fun EntryCard(entry: DiaryEntry, d: DiaryUiState, controller: DiaryController, partnerName: String?, onClick: () -> Unit) {
    Card(
        shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
    ) {
        entry.media.firstOrNull()?.let { first ->
            Box(Modifier.fillMaxWidth().height(200.dp)) {
                RemoteImage(first.path, d, controller, Modifier.fillMaxSize())
                if (entry.media.size > 1) {
                    Surface(
                        shape = CircleShape,
                        color = Color.Black.copy(alpha = 0.45f),
                        contentColor = Color.White,
                        modifier = Modifier.align(Alignment.BottomEnd).padding(10.dp),
                    ) {
                        Row(Modifier.padding(horizontal = 10.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(OurverseIcons.Photos, contentDescription = null, modifier = Modifier.size(16.dp))
                            Text("${entry.media.size}", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(start = 4.dp))
                        }
                    }
                }
            }
        }
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row {
                Text(shortDate(entry.memoryDateIso), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary, modifier = Modifier.weight(1f))
                if (entry.reactedBy.isNotEmpty()) {
                    Icon(
                        OurverseIcons.HeartFilled,
                        contentDescription = stringResource(R.string.heart_received),
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(16.dp).padding(end = 2.dp),
                    )
                }
                Text(
                    if (d.isMine(entry)) stringResource(R.string.diary_you) else partnerName ?: stringResource(R.string.partner_fallback),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            entry.title?.takeIf { it.isNotEmpty() }?.let { Text(it, style = MaterialTheme.typography.titleMedium) }
            if (entry.content.isNotEmpty()) {
                Text(entry.content, style = MaterialTheme.typography.bodyMedium, maxLines = 3, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
private fun DraftRow(draft: DiaryDraft, onClick: () -> Unit) {
    val warn = draft.status == DraftStatus.Failed || draft.status == DraftStatus.Conflict
    val tint = if (warn) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant
    Card(
        shape = RoundedCornerShape(18.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
    ) {
        Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(if (warn) OurverseIcons.Alert else OurverseIcons.Pencil, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
            Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                Text(draftPreview(draft), style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(draftStatus(draft), style = MaterialTheme.typography.bodySmall, color = tint)
            }
            if (draft.status == DraftStatus.Publishing) {
                CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            } else {
                Icon(OurverseIcons.Chevron, contentDescription = null, tint = MaterialTheme.colorScheme.outline, modifier = Modifier.size(18.dp))
            }
        }
    }
}

@Composable
private fun draftPreview(draft: DiaryDraft): String = draft.title.trim().ifEmpty { draft.content.trim() }.ifEmpty {
    if (draft.photos.isEmpty()) stringResource(R.string.diary_empty_draft)
    else pluralStringResource(R.plurals.diary_photos, draft.photos.size, draft.photos.size)
}

@Composable
private fun draftStatus(draft: DiaryDraft): String = when (draft.status) {
    DraftStatus.Publishing -> stringResource(R.string.diary_publishing)
    DraftStatus.Failed -> draft.error?.let { stringResource(errorMessage(it)) } ?: stringResource(R.string.diary_failed)
    DraftStatus.Conflict -> stringResource(R.string.diary_conflict_short)
    DraftStatus.Editing -> stringResource(if (draft.isEdit) R.string.diary_editing else R.string.diary_unsent)
}

/** Private photo through a short-lived signed URL (requested when shown; the controller refreshes it before expiry). */
@Composable
fun RemoteImage(path: String, d: DiaryUiState, controller: DiaryController, modifier: Modifier = Modifier, contentScale: ContentScale = ContentScale.Crop) {
    LaunchedEffect(path) { controller.requestMedia(listOf(path)) }
    val url = d.mediaUrls[path]
    val placeholder = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surfaceVariant)
    Box(modifier, contentAlignment = Alignment.Center) {
        if (url == null) {
            Box(placeholder)
        } else {
            SubcomposeAsyncImage(
                model = url,
                contentDescription = stringResource(R.string.memory_photo),
                contentScale = contentScale,
                loading = { Box(placeholder) },
                error = { Box(placeholder, contentAlignment = Alignment.Center) { Icon(OurverseIcons.Alert, contentDescription = null) } },
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

// ---------------------------------------------------------------------------------------------
// Detail (DIA-02)
// ---------------------------------------------------------------------------------------------

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DiaryDetailScreen(deps: DiaryDeps, entryId: String, partnerName: String?, onBack: () -> Unit, onEdit: (String) -> Unit) {
    val d by deps.controller.state.collectAsStateWithLifecycle()
    val entry = d.entry(entryId)
    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    BackHandler(onBack = onBack)
    Scaffold(
        topBar = {
            TopAppBar(
                title = {},
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(OurverseIcons.Back, contentDescription = stringResource(R.string.back)) }
                },
                actions = {
                    if (entry != null && d.isMine(entry)) {
                        IconButton(onClick = { menu = true }) { Icon(OurverseIcons.More, contentDescription = stringResource(R.string.more_options)) }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(
                                text = { Text(stringResource(R.string.edit)) },
                                leadingIcon = { Icon(OurverseIcons.Pencil, contentDescription = null) },
                                onClick = { menu = false; deps.controller.editEntry(entry.id)?.let(onEdit) },
                            )
                            DropdownMenuItem(
                                text = { Text(stringResource(R.string.delete), color = MaterialTheme.colorScheme.error) },
                                leadingIcon = { Icon(OurverseIcons.Trash, contentDescription = null, tint = MaterialTheme.colorScheme.error) },
                                onClick = { menu = false; confirmDelete = true },
                            )
                        }
                    }
                },
            )
        },
    ) { padding ->
        if (entry == null) {
            Column(Modifier.padding(padding).fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Icon(OurverseIcons.Book, contentDescription = null, modifier = Modifier.size(40.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(stringResource(R.string.entry_gone_title), style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(top = 12.dp))
                Text(stringResource(R.string.entry_gone_body), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            return@Scaffold
        }
        Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (entry.media.isNotEmpty()) {
                val pager = rememberPagerState { entry.media.size }
                Box(Modifier.fillMaxWidth().height(360.dp).clip(RoundedCornerShape(22.dp))) {
                    HorizontalPager(pager, key = { entry.media[it].id }) { page ->
                        RemoteImage(entry.media[page].path, d, deps.controller, Modifier.fillMaxSize(), ContentScale.Fit)
                    }
                    if (entry.media.size > 1) {
                        Row(Modifier.align(Alignment.BottomCenter).padding(10.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            repeat(entry.media.size) { i ->
                                Box(
                                    Modifier.size(7.dp).clip(CircleShape)
                                        .background(if (i == pager.currentPage) Color.White else Color.White.copy(alpha = 0.45f)),
                                )
                            }
                        }
                    }
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(shortDate(entry.memoryDateIso), style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary)
                entry.title?.takeIf { it.isNotEmpty() }?.let { Text(it, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold) }
                Text(
                    if (d.isMine(entry)) stringResource(R.string.you_wrote)
                    else stringResource(R.string.partner_wrote, partnerName ?: stringResource(R.string.partner_fallback)),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                if (entry.content.isNotEmpty()) Text(entry.content, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(top = 4.dp))
                HeartRow(entry, mine = d.isMine(entry), partnerName = partnerName, onToggle = { deps.controller.toggleHeart(entry.id) })
            }
        }
    }
    if (confirmDelete && entry != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.delete_entry_title)) },
            text = { Text(stringResource(R.string.delete_entry_body)) },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; deps.controller.delete(entry.id); onBack() }) {
                    Text(stringResource(R.string.delete_entry), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** Partner's entry: a heart toggle. Own entry: shows whether the partner left a heart (P1, D-012). */
@Composable
private fun HeartRow(entry: DiaryEntry, mine: Boolean, partnerName: String?, onToggle: () -> Unit) {
    val hearted = entry.reactedBy.isNotEmpty()
    if (mine) {
        if (!hearted) return
        Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(OurverseIcons.HeartFilled, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
            Text(
                stringResource(R.string.partner_hearted, partnerName ?: stringResource(R.string.partner_fallback)),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 6.dp),
            )
        }
        return
    }
    val haptics = LocalHapticFeedback.current
    FilterChip(
        selected = hearted,
        onClick = { haptics.performHapticFeedback(HapticFeedbackType.ContextClick); onToggle() },
        label = { Text(stringResource(if (hearted) R.string.hearted else R.string.send_heart)) },
        leadingIcon = {
            Icon(
                if (hearted) OurverseIcons.HeartFilled else OurverseIcons.Heart,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(18.dp),
            )
        },
        shape = CircleShape,
        modifier = Modifier.padding(top = 8.dp).testTag("diary.heart"),
    )
}

// ---------------------------------------------------------------------------------------------
// Editor (DIA-01/02/03): every change lands in the local draft, so leaving or killing the app keeps it.
// ---------------------------------------------------------------------------------------------

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DiaryEditorScreen(deps: DiaryDeps, draftId: String, onClose: () -> Unit) {
    val controller = deps.controller
    val d by controller.state.collectAsStateWithLifecycle()
    val draft = d.draft(draftId)
    var title by rememberSaveable(draftId) { mutableStateOf(draft?.title.orEmpty()) }
    var content by rememberSaveable(draftId) { mutableStateOf(draft?.content.orEmpty()) }
    var dateIso by rememberSaveable(draftId) { mutableStateOf(draft?.memoryDateIso ?: d.todayIso) }
    var processing by remember { mutableIntStateOf(0) }
    var photoError by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var pickingDate by remember { mutableStateOf(false) }
    var wasPublishing by remember { mutableStateOf(false) }
    val publishing = draft?.status == DraftStatus.Publishing
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    fun save() {
        val current = controller.state.value.draft(draftId) ?: return
        if (current.status == DraftStatus.Publishing) return
        if (current.title == title && current.content == content && current.memoryDateIso == dateIso) return
        controller.updateDraft(draftId, title, content, dateIso)
    }
    val close = { save(); onClose() }

    // Debounced autosave while typing.
    LaunchedEffect(title, content, dateIso) { delay(400); save() }
    LaunchedEffect(draft?.status) { if (draft?.status == DraftStatus.Publishing) wasPublishing = true }
    // Published (or discarded elsewhere): the draft left the shared state.
    LaunchedEffect(draft == null) { if (draft == null && wasPublishing) onClose() }
    BackHandler(enabled = !publishing, onBack = close)

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(DiaryRules.MAX_PHOTOS)) { uris: List<Uri> ->
        val room = DiaryRules.MAX_PHOTOS - (controller.state.value.draft(draftId)?.photos?.size ?: 0) - processing
        val chosen = uris.take(room.coerceAtLeast(0))
        if (chosen.isEmpty()) return@rememberLauncherForActivityResult
        processing += chosen.size
        scope.launch {
            val done = mutableListOf<LocalPhoto>()
            var failed = false
            for (uri in chosen) {
                runCatching { withContext(Dispatchers.IO) { PhotoProcessor.process(context.contentResolver, uri, deps.draftDirectory) } }
                    .onSuccess { done += it }
                    .onFailure { e ->
                        // Class name only: never the URI or any photo content.
                        android.util.Log.w("Ourverse", "photo processing failed: ${e::class.simpleName}")
                        failed = true
                    }
                processing -= 1
            }
            controller.addPhotos(draftId, done)
            if (failed) photoError = true
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(stringResource(if (draft?.isEdit == true) R.string.editor_edit else R.string.editor_new)) },
                navigationIcon = {
                    IconButton(onClick = close, enabled = !publishing) { Icon(OurverseIcons.Close, contentDescription = stringResource(R.string.close)) }
                },
                actions = {
                    if (publishing) {
                        CircularProgressIndicator(Modifier.padding(end = 16.dp).size(22.dp), strokeWidth = 2.dp)
                    } else {
                        TextButton(enabled = draft != null && processing == 0, onClick = { save(); controller.publish(draftId) }) {
                            Text(stringResource(if (draft?.isEdit == true) R.string.save else R.string.publish), fontWeight = FontWeight.SemiBold)
                        }
                    }
                },
            )
        },
    ) { padding ->
        if (draft == null) {
            Box(Modifier.padding(padding).fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Scaffold
        }
        Column(
            Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            StatusCard(draft, controller, onClose)
            OutlinedTextField(
                value = title,
                onValueChange = { title = it },
                enabled = !publishing,
                placeholder = { Text(stringResource(R.string.title_hint)) },
                textStyle = MaterialTheme.typography.titleMedium,
                supportingText = { Counter(title.length, DiaryRules.MAX_TITLE) },
                isError = title.length > DiaryRules.MAX_TITLE,
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = content,
                onValueChange = { content = it },
                enabled = !publishing,
                placeholder = { Text(stringResource(R.string.content_hint)) },
                supportingText = { Counter(content.length, DiaryRules.MAX_CONTENT) },
                isError = content.length > DiaryRules.MAX_CONTENT,
                modifier = Modifier.fillMaxWidth().heightIn(min = 180.dp),
            )
            Card(
                shape = RoundedCornerShape(16.dp),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
                modifier = Modifier.fillMaxWidth().clickable(enabled = !publishing) { pickingDate = true },
            ) {
                Row(Modifier.padding(16.dp)) {
                    Text(stringResource(R.string.memory_date), modifier = Modifier.weight(1f))
                    Text(shortDate(dateIso), color = MaterialTheme.colorScheme.primary)
                }
            }
            Text(stringResource(R.string.photos_header, draft.photos.size), style = MaterialTheme.typography.titleSmall)
            PhotoGrid(
                photos = draft.photos,
                processing = processing,
                enabled = !publishing,
                d = d,
                deps = deps,
                onRemove = { controller.removePhoto(draftId, it) },
                onAdd = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
            )
            Text(stringResource(R.string.photos_footer), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            TextButton(onClick = { confirmDiscard = true }, enabled = !publishing) {
                Text(stringResource(R.string.discard_draft), color = MaterialTheme.colorScheme.error)
            }
            Text(stringResource(R.string.draft_footer), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    if (pickingDate) {
        MemoryDateDialog(dateIso, d.todayIso, onDismiss = { pickingDate = false }) { dateIso = it; pickingDate = false }
    }
    if (confirmDiscard) {
        AlertDialog(
            onDismissRequest = { confirmDiscard = false },
            title = { Text(stringResource(R.string.discard_draft_title)) },
            confirmButton = {
                TextButton(onClick = { confirmDiscard = false; controller.discardDraft(draftId); onClose() }) {
                    Text(stringResource(R.string.discard_draft), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmDiscard = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
    if (photoError) {
        AlertDialog(
            onDismissRequest = { photoError = false },
            title = { Text(stringResource(R.string.photo_error_title)) },
            text = { Text(stringResource(R.string.photo_error_body)) },
            confirmButton = { TextButton(onClick = { photoError = false }) { Text(stringResource(R.string.dismiss)) } },
        )
    }
}

@Composable
private fun Counter(count: Int, max: Int) {
    Text(
        "$count/$max",
        style = MaterialTheme.typography.labelSmall,
        color = if (count > max) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
private fun StatusCard(draft: DiaryDraft, controller: DiaryController, onClose: () -> Unit) {
    val body: @Composable () -> Unit = when (draft.status) {
        DraftStatus.Failed -> {
            {
                Text(draft.error?.let { stringResource(errorMessage(it)) } ?: stringResource(R.string.publish_failed))
                if (draft.error?.code == ErrorCode.NETWORK || draft.error?.code == ErrorCode.UNKNOWN) {
                    TextButton(onClick = { controller.publish(draft.id) }) { Text(stringResource(R.string.retry)) }
                }
            }
        }
        DraftStatus.Conflict -> {
            {
                Text(stringResource(R.string.conflict_body))
                TextButton(onClick = { controller.resolveConflict(draft.id, keepMine = true) }) { Text(stringResource(R.string.keep_mine)) }
                TextButton(onClick = { controller.resolveConflict(draft.id, keepMine = false); onClose() }) {
                    Text(stringResource(R.string.reload_theirs), color = MaterialTheme.colorScheme.error)
                }
            }
        }
        DraftStatus.Publishing -> { { Text(stringResource(R.string.diary_publishing)) } }
        DraftStatus.Editing -> return
    }
    Card(
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(
            containerColor = if (draft.status == DraftStatus.Publishing) MaterialTheme.colorScheme.secondaryContainer else MaterialTheme.colorScheme.errorContainer,
        ),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(14.dp)) { body() }
    }
}

@Composable
private fun PhotoGrid(
    photos: List<DraftPhoto>,
    processing: Int,
    enabled: Boolean,
    d: DiaryUiState,
    deps: DiaryDeps,
    onRemove: (String) -> Unit,
    onAdd: () -> Unit,
) {
    // A plain 3-column grid inside the scrolling column (≤ 9 photos, so no lazy grid needed).
    val cells: List<@Composable (Modifier) -> Unit> = buildList {
        photos.forEach { photo ->
            add { m -> PhotoTile(photo, d, deps, enabled, m) { onRemove(photo.key) } }
        }
        repeat(processing) {
            add { m -> Box(m.clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(24.dp)) } }
        }
        if (photos.size + processing < DiaryRules.MAX_PHOTOS) {
            add { m ->
                val label = stringResource(R.string.add_photo)
                Box(
                    m.clip(RoundedCornerShape(12.dp))
                        .border(1.5.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(12.dp))
                        .clickable(enabled = enabled, onClick = onAdd)
                        .semantics { contentDescription = label },
                    contentAlignment = Alignment.Center,
                ) { Icon(OurverseIcons.Plus, contentDescription = null, tint = MaterialTheme.colorScheme.primary) }
            }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        cells.chunked(3).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { cell -> cell(Modifier.weight(1f).aspectRatio(1f)) }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun PhotoTile(photo: DraftPhoto, d: DiaryUiState, deps: DiaryDeps, enabled: Boolean, modifier: Modifier, onRemove: () -> Unit) {
    Box(modifier.clip(RoundedCornerShape(12.dp))) {
        val name = photo.fileName
        val path = photo.path
        if (name != null) {
            AsyncImage(model = File(deps.draftDirectory, name), contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else if (path != null) {
            RemoteImage(path, d, deps.controller, Modifier.fillMaxSize())
        }
        IconButton(onClick = onRemove, enabled = enabled, modifier = Modifier.align(Alignment.TopEnd).size(36.dp)) {
            Box(Modifier.size(24.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f)), contentAlignment = Alignment.Center) {
                Icon(OurverseIcons.Close, contentDescription = stringResource(R.string.remove_photo), tint = Color.White, modifier = Modifier.size(14.dp))
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MemoryDateDialog(currentIso: String, todayIso: String, onDismiss: () -> Unit, onPick: (String) -> Unit) {
    // Material DatePicker works in UTC-midnight millis; "today" is the couple's today from the controller.
    fun millis(iso: String) = runCatching { LocalDate.parse(iso).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrNull()
    val maxMillis = millis(todayIso) ?: Long.MAX_VALUE
    val state = rememberDatePickerState(
        initialSelectedDateMillis = millis(currentIso),
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= maxMillis
        },
    )
    val selected = state.selectedDateMillis?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toString() }
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(enabled = selected != null, onClick = { selected?.let(onPick) }) { Text(stringResource(R.string.save)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    ) {
        DatePicker(state = state, title = { Text(stringResource(R.string.memory_date), Modifier.padding(start = 24.dp, top = 16.dp)) })
    }
}

// ---------------------------------------------------------------------------------------------
// Home card
// ---------------------------------------------------------------------------------------------

@Composable
fun LatestMemoryCard(entry: DiaryEntry?, onOpen: () -> Unit) {
    Card(
        shape = RoundedCornerShape(24.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
        modifier = Modifier.fillMaxWidth().clickable(onClick = onOpen),
    ) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(OurverseIcons.Book, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.width(36.dp))
            Column(Modifier.weight(1f).padding(start = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    stringResource(if (entry == null) R.string.shared_diary else R.string.latest_memory),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                if (entry != null) {
                    val headline = entry.title?.takeIf { it.isNotEmpty() } ?: entry.content.takeIf { it.isNotEmpty() }
                        ?: pluralStringResource(R.plurals.diary_photos, entry.media.size, entry.media.size)
                    Text(headline, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Text(shortDate(entry.memoryDateIso), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                } else {
                    Text(stringResource(R.string.diary_cta), style = MaterialTheme.typography.titleSmall)
                }
            }
            Icon(OurverseIcons.Chevron, contentDescription = null, tint = MaterialTheme.colorScheme.outline, modifier = Modifier.size(18.dp))
        }
    }
}
