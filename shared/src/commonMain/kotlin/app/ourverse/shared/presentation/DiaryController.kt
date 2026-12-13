package app.ourverse.shared.presentation

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.data.local.DiaryCache
import app.ourverse.shared.domain.diary.DiaryDraft
import app.ourverse.shared.domain.diary.DiaryEntry
import app.ourverse.shared.domain.diary.DiaryFilter
import app.ourverse.shared.domain.diary.DiaryRepository
import app.ourverse.shared.domain.diary.DiaryRules
import app.ourverse.shared.domain.diary.DraftPhoto
import app.ourverse.shared.domain.diary.DraftStatus
import app.ourverse.shared.domain.diary.LocalPhoto
import app.ourverse.shared.domain.diary.MediaSpec
import app.ourverse.shared.domain.love.LoveCalendar
import app.ourverse.shared.platform.DraftPhotoStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlin.random.Random
import kotlin.time.Clock
import kotlin.uuid.Uuid

data class DiaryUiState(
    /** Published entries, newest first (memory_date, created_at, id). */
    val entries: List<DiaryEntry> = emptyList(),
    /** Local drafts of this user in this space, newest first. */
    val drafts: List<DiaryDraft> = emptyList(),
    val myUserId: String? = null,
    /** Nothing cached yet and the first page is loading. */
    val loading: Boolean = false,
    val refreshing: Boolean = false,
    val loadingMore: Boolean = false,
    val canLoadMore: Boolean = false,
    /** Showing cached content because the last refresh failed transiently. */
    val stale: Boolean = false,
    val error: AppError? = null,
    /** Private object path → short-lived signed URL. */
    val mediaUrls: Map<String, String> = emptyMap(),
    /** Couple-local today, the upper bound for memory dates. */
    val todayIso: String = "",
    /** Timeline filter (P1); [entries] stays the full timeline, [visibleEntries] is what the list shows. */
    val filter: DiaryFilter = DiaryFilter.None,
) {
    val visibleEntries: List<DiaryEntry> =
        if (filter.isActive) entries.filter { filter.matches(it, myUserId) } else entries

    fun draft(id: String): DiaryDraft? = drafts.firstOrNull { it.id == id }
    fun entry(id: String): DiaryEntry? = entries.firstOrNull { it.id == id }
    fun isMine(entry: DiaryEntry): Boolean = entry.authorId == myUserId

    companion object {
        val Initial = DiaryUiState()
    }
}

/**
 * Shared diary state machine (DIA-01/02/03): cached timeline with cursor pagination, drafts that survive
 * restart, and an idempotent publish pipeline prepare → upload → publish/update. Transient failures retry
 * with exponential backoff + jitter; validation, permission and conflict errors never retry blindly (spec §8).
 */
class DiaryController(
    private val repository: DiaryRepository,
    private val cache: DiaryCache,
    private val photos: DraftPhotoStore,
    private val scope: CoroutineScope,
    private val clock: Clock = Clock.System,
    private val random: () -> Double = { Random.nextDouble() },
    private val retryDelaysMillis: List<Long> = listOf(1_000, 3_000, 9_000),
) {
    private val _state = MutableStateFlow(DiaryUiState())
    val state: StateFlow<DiaryUiState> = _state.asStateFlow()

    private var userId: String? = null
    private var coupleId: String? = null
    private var timeZone: TimeZone = TimeZone.UTC
    private val jobs = mutableListOf<Job>()
    private val publishing = mutableMapOf<String, Job>()
    private val deleteOperations = mutableMapOf<String, String>()
    /** Entry id → heart state the user wants but the server has not confirmed yet. */
    private val heartWanted = mutableMapOf<String, Boolean>()
    private val heartSending = mutableSetOf<String>()
    private val urlExpiry = mutableMapOf<String, Long>()
    /** Last timeline refresh start; a same-scope rebind (foreground) refreshes again after FOREGROUND_REFRESH_MS. */
    private var lastRefreshAt = Long.MIN_VALUE / 2
    private var refreshAgain = false
    private val urlsInFlight = mutableSetOf<String>()

    fun watch(onChange: (DiaryUiState) -> Unit): Cancellable {
        val job = scope.launch { state.collect { onChange(it) } }
        return Cancellable { job.cancel() }
    }

    // ---- scope

    /**
     * Called whenever the root state changes. A different user or couple purges every row and draft file of
     * the old scope (sign-out, disconnect, revocation); the cache never mixes scopes (spec §7).
     */
    fun bind(userId: String?, coupleId: String?, timeZoneId: String?) {
        timeZoneId?.let { id -> runCatching { TimeZone.of(id) }.getOrNull()?.let { timeZone = it } }
        if (userId == this.userId && coupleId == this.coupleId) {
            _state.update { it.copy(todayIso = today().toString()) }
            // Same scope re-bound: the app bootstrapped again (launch, foreground, reconnect — spec §8).
            // Refresh the timeline too, at most every FOREGROUND_REFRESH_MS.
            if (coupleId != null && now() - lastRefreshAt >= FOREGROUND_REFRESH_MS) refresh()
            return
        }
        cancelAll()
        this.userId = userId
        this.coupleId = coupleId
        urlExpiry.clear()
        deleteOperations.clear()
        refreshAgain = false
        lastRefreshAt = Long.MIN_VALUE / 2

        if (userId == null) {
            cache.purgeAll()
            photos.deleteAll()
            _state.value = DiaryUiState()
            return
        }
        val dropped = cache.purgeOutside(userId, coupleId ?: "")
        dropped.forEach(::deleteFiles)
        if (coupleId == null) {
            _state.value = DiaryUiState(myUserId = userId)
            return
        }
        val entries = cache.entries(userId, coupleId)
        val drafts = cache.drafts(userId, coupleId)
        _state.value = DiaryUiState(
            entries = entries,
            drafts = drafts,
            myUserId = userId,
            loading = entries.isEmpty(),
            canLoadMore = cache.nextCursor(userId, coupleId) != null,
            todayIso = today().toString(),
        )
        refresh()
        // A publish interrupted by process death resumes with the same ids.
        drafts.filter { it.status == DraftStatus.Publishing }.forEach { startPublish(it.id) }
    }

    // ---- timeline (DIA-03)

    fun refresh() {
        val (user, couple) = scopeOrNull() ?: return
        if (_state.value.refreshing) {
            // Signal/timer during an in-flight refresh: run once more afterwards instead of dropping it.
            refreshAgain = true
            return
        }
        lastRefreshAt = now()
        _state.update { it.copy(refreshing = true, error = null) }
        launchJob {
            try {
                val page = repository.list(null, DiaryRules.PAGE_SIZE)
                if (!inScope(user, couple)) return@launchJob
                cache.replaceEntries(user, couple, page.entries, page.nextCursor, clock.now().toEpochMilliseconds())
                _state.update {
                    it.copy(entries = withWantedHearts(page.entries), canLoadMore = page.nextCursor != null, stale = false, error = null)
                }
            } catch (e: OurverseException) {
                if (inScope(user, couple)) report(e.error, markStale = true)
            } finally {
                if (inScope(user, couple)) {
                    _state.update { it.copy(refreshing = false, loading = false) }
                    if (refreshAgain) {
                        refreshAgain = false
                        refresh()
                    } else {
                        fillFilter()
                    }
                }
            }
        }
    }

    fun loadMore() {
        val (user, couple) = scopeOrNull() ?: return
        val current = _state.value
        if (current.loadingMore || current.refreshing || !current.canLoadMore) return
        val cursor = cache.nextCursor(user, couple) ?: return
        _state.update { it.copy(loadingMore = true) }
        launchJob {
            var loaded = false
            try {
                val page = repository.list(cursor, DiaryRules.PAGE_SIZE)
                if (!inScope(user, couple)) return@launchJob
                cache.appendEntries(user, couple, page.entries, page.nextCursor)
                _state.update { s ->
                    s.copy(entries = sorted(s.entries.filterNot { e -> page.entries.any { it.id == e.id } } + page.entries),
                        canLoadMore = page.nextCursor != null)
                }
                loaded = true
            } catch (e: OurverseException) {
                if (inScope(user, couple)) report(e.error, markStale = true)
            } finally {
                if (inScope(user, couple)) {
                    _state.update { it.copy(loadingMore = false) }
                    // Only after a successful page, so an offline filter does not spin on failures.
                    if (loaded) fillFilter()
                }
            }
        }
    }

    /**
     * Shows only matching entries (D-013). Filtering runs on device over the cached timeline, so it works
     * offline; older pages are fetched until a page of matches is visible or the timeline ends.
     */
    fun setFilter(filter: DiaryFilter) {
        if (filter == _state.value.filter) return
        _state.update { it.copy(filter = filter) }
        fillFilter()
    }

    private fun fillFilter() {
        val s = _state.value
        if (s.filter.isActive && s.canLoadMore && s.visibleEntries.size < DiaryRules.PAGE_SIZE) loadMore()
    }

    /** Requests signed URLs for private photos that are missing or about to expire (URLs live 5 min). */
    fun requestMedia(paths: List<String>) {
        val (user, couple) = scopeOrNull() ?: return
        val now = clock.now().toEpochMilliseconds()
        val needed = paths.distinct().filter { p ->
            p !in urlsInFlight && (urlExpiry[p]?.let { it - now < URL_REFRESH_MARGIN_MS } ?: true)
        }
        if (needed.isEmpty()) return
        urlsInFlight += needed
        launchJob {
            try {
                val urls = repository.signedUrls(needed)
                if (!inScope(user, couple)) return@launchJob
                val expiry = clock.now().toEpochMilliseconds() + URL_LIFETIME_MS
                urls.keys.forEach { urlExpiry[it] = expiry }
                _state.update { it.copy(mediaUrls = it.mediaUrls + urls) }
            } catch (_: OurverseException) {
                // Images show a retry placeholder; the next request tries again.
            } finally {
                urlsInFlight -= needed.toSet()
            }
        }
    }

    // ---- drafts (DIA-01/03)

    /** Starts a new draft dated couple-local today; returns its id (also the future entry id). */
    fun newDraft(): String {
        val draft = DiaryDraft(id = Uuid.random().toString(), memoryDateIso = today().toString(), updatedAtMillis = now())
        saveDraft(draft)
        return draft.id
    }

    /** Opens (or reuses) a draft editing one of my entries; null if the entry is not mine. */
    fun editEntry(entryId: String): String? {
        _state.value.draft(entryId)?.let { return it.id }
        val entry = _state.value.entry(entryId)?.takeIf { _state.value.isMine(it) } ?: return null
        saveDraft(
            DiaryDraft(
                id = entry.id,
                baseVersion = entry.version,
                title = entry.title.orEmpty(),
                content = entry.content,
                memoryDateIso = entry.memoryDateIso,
                photos = entry.media.sortedBy { it.sortOrder }.map {
                    DraftPhoto(key = it.id, mediaId = it.id, path = it.path, width = it.width, height = it.height,
                        byteSize = it.byteSize, mimeType = it.mimeType, uploaded = true)
                },
                updatedAtMillis = now(),
            ),
        )
        return entry.id
    }

    fun updateDraft(id: String, title: String, content: String, memoryDateIso: String) = editable(id) {
        it.copy(title = title, content = content, memoryDateIso = memoryDateIso)
    }

    /** Adds processed photos; anything beyond the 9-photo limit is dropped and its file deleted. */
    fun addPhotos(id: String, added: List<LocalPhoto>) {
        val draft = _state.value.draft(id)
        if (draft == null || draft.status == DraftStatus.Publishing) {
            added.forEach { photos.delete(it.fileName) }
            return
        }
        val room = (DiaryRules.MAX_PHOTOS - draft.photos.size).coerceAtLeast(0)
        added.drop(room).forEach { photos.delete(it.fileName) }
        editable(id) { d ->
            d.copy(photos = d.photos + added.take(room).map {
                DraftPhoto(key = Uuid.random().toString(), fileName = it.fileName, width = it.width, height = it.height,
                    byteSize = it.byteSize, mimeType = it.mimeType)
            })
        }
    }

    fun removePhoto(id: String, key: String) = editable(id) { d ->
        d.photos.firstOrNull { it.key == key }?.fileName?.let(photos::delete)
        d.copy(photos = d.photos.filterNot { it.key == key })
    }

    fun movePhoto(id: String, key: String, toIndex: Int) = editable(id) { d ->
        val photo = d.photos.firstOrNull { it.key == key } ?: return@editable d
        val rest = d.photos.filterNot { it.key == key }.toMutableList()
        rest.add(toIndex.coerceIn(0, rest.size), photo)
        d.copy(photos = rest)
    }

    fun discardDraft(id: String) {
        val (user, couple) = scopeOrNull() ?: return
        publishing.remove(id)?.cancel()
        val draft = _state.value.draft(id) ?: return
        deleteFiles(draft)
        cache.deleteDraft(user, couple, id)
        _state.update { s -> s.copy(drafts = s.drafts.filterNot { it.id == id }) }
    }

    // ---- publish (DIA-01/02)

    fun publish(id: String) {
        val draft = _state.value.draft(id) ?: return
        if (draft.status == DraftStatus.Publishing) return
        DiaryRules.validate(draft.title, draft.content, draft.memoryDateIso, draft.photos.size, today())?.let { error ->
            saveDraft(draft.withError(DraftStatus.Failed, error))
            return
        }
        saveDraft(
            draft.copy(
                status = DraftStatus.Publishing, errorCode = null, errorDetail = null,
                publishOperationId = draft.publishOperationId ?: Uuid.random().toString(),
            ),
        )
        startPublish(id)
    }

    /**
     * Version conflict (spec §8): the local draft is preserved and the user chooses. [keepMine] re-bases the
     * draft on the latest server version; otherwise the draft is dropped and the server version reloaded.
     */
    fun resolveConflict(id: String, keepMine: Boolean) {
        val (user, couple) = scopeOrNull() ?: return
        val draft = _state.value.draft(id) ?: return
        if (!keepMine) {
            discardDraft(id)
            refresh()
            return
        }
        launchJob {
            try {
                val page = repository.list(null, DiaryRules.PAGE_SIZE)
                if (!inScope(user, couple)) return@launchJob
                cache.replaceEntries(user, couple, page.entries, page.nextCursor, now())
                _state.update { it.copy(entries = page.entries, canLoadMore = page.nextCursor != null) }
                val latest = page.entries.firstOrNull { it.id == id } ?: _state.value.entry(id)
                if (latest == null) {
                    saveDraft(draft.withError(DraftStatus.Failed, AppError(ErrorCode.CONFLICT, "DELETED")))
                    return@launchJob
                }
                val serverMedia = latest.media.map { it.id }.toSet()
                saveDraft(
                    draft.copy(
                        baseVersion = latest.version,
                        photos = draft.photos.filter { it.isNew || it.mediaId in serverMedia },
                        publishOperationId = null, status = DraftStatus.Editing, errorCode = null, errorDetail = null,
                        updatedAtMillis = now(),
                    ),
                )
            } catch (e: OurverseException) {
                if (inScope(user, couple)) report(e.error, markStale = true)
            }
        }
    }

    fun delete(entryId: String) {
        val (user, couple) = scopeOrNull() ?: return
        val entry = _state.value.entry(entryId)?.takeIf { _state.value.isMine(it) } ?: return
        val operationId = deleteOperations.getOrPut(entryId) { Uuid.random().toString() }
        launchJob {
            try {
                val cleanup = repository.delete(entry.id, entry.version, operationId)
                deleteOperations.remove(entryId)
                if (!inScope(user, couple)) return@launchJob
                cache.deleteEntry(user, couple, entryId)
                _state.update { s -> s.copy(entries = s.entries.filterNot { it.id == entryId }) }
                discardDraft(entryId)
                removeQuietly(cleanup)
            } catch (e: OurverseException) {
                if (!e.error.code.isRetriable) deleteOperations.remove(entryId)
                if (!inScope(user, couple)) return@launchJob
                report(e.error, markStale = false)
                if (e.error.code == ErrorCode.CONFLICT) refresh()
            }
        }
    }

    // ---- reactions (P1)

    /**
     * Optimistically flips the caller's heart on a partner's entry. Taps while a request is in flight only
     * change the wanted state; one sender per entry then sends the latest value, so the server ends where
     * the user left it. On failure the heart goes back to the last confirmed state.
     */
    fun toggleHeart(entryId: String) {
        val (user, couple) = scopeOrNull() ?: return
        val current = _state.value
        val me = current.myUserId ?: return
        val entry = current.entry(entryId) ?: return
        if (entry.authorId == me) return
        val wasOn = me in entry.reactedBy
        applyHeart(user, couple, entryId, me, !wasOn)
        heartWanted[entryId] = !wasOn
        if (!heartSending.add(entryId)) return
        launchJob {
            var confirmed = wasOn
            try {
                while (true) {
                    val target = heartWanted[entryId] ?: break
                    repository.setReaction(entryId, target)
                    confirmed = target
                    if (heartWanted[entryId] == target) {
                        heartWanted.remove(entryId)
                        break
                    }
                }
            } catch (e: OurverseException) {
                heartWanted.remove(entryId)
                if (!inScope(user, couple)) return@launchJob
                applyHeart(user, couple, entryId, me, confirmed)
                // The entry was deleted or the space closed meanwhile: quietly show the server's view.
                if (e.error.code == ErrorCode.CONFLICT || e.error.code == ErrorCode.FORBIDDEN) refresh()
                else report(e.error, markStale = false)
            } finally {
                heartSending.remove(entryId)
            }
        }
    }

    private fun withWantedHearts(entries: List<DiaryEntry>): List<DiaryEntry> {
        val me = _state.value.myUserId ?: return entries
        if (heartWanted.isEmpty()) return entries
        return entries.map { e ->
            val on = heartWanted[e.id] ?: return@map e
            val others = e.reactedBy.filterNot { it == me }
            e.copy(reactedBy = if (on) others + me else others)
        }
    }

    private fun applyHeart(user: String, couple: String, entryId: String, me: String, on: Boolean) {
        if (!inScope(user, couple)) return
        val entry = _state.value.entry(entryId) ?: return
        val others = entry.reactedBy.filterNot { it == me }
        val updated = entry.copy(reactedBy = if (on) others + me else others)
        if (updated == entry) return
        cache.upsertEntry(user, couple, updated)
        _state.update { s -> s.copy(entries = s.entries.map { if (it.id == entryId) updated else it }) }
    }

    fun dismissError() = _state.update { it.copy(error = null) }

    // ---- internals

    private fun startPublish(id: String) {
        val (user, couple) = scopeOrNull() ?: return
        if (publishing[id]?.isActive == true) return
        publishing[id] = scope.launch {
            var attempt = 0
            var mediaReset = false
            var operationReset = false
            while (true) {
                try {
                    runPipeline(user, couple, id)
                    return@launch
                } catch (e: CancellationException) {
                    throw e
                } catch (e: OurverseException) {
                    if (!inScope(user, couple)) return@launch
                    val error = e.error
                    val draft = _state.value.draft(id) ?: return@launch
                    when {
                        // Upload slots expire after 24 h (or an object went missing): get fresh ones once.
                        error.code == ErrorCode.INVALID_INPUT && error.detail in MEDIA_RESET && !mediaReset -> {
                            mediaReset = true
                            saveDraft(draft.copy(
                                photos = draft.photos.map { if (it.isNew) it.copy(mediaId = null, path = null, uploaded = false) else it },
                                prepareOperationId = null,
                                publishOperationId = Uuid.random().toString(),
                            ))
                        }
                        error.code == ErrorCode.INVALID_INPUT && error.detail == "OPERATION_ID_REUSED" && !operationReset -> {
                            operationReset = true
                            saveDraft(draft.copy(prepareOperationId = null, publishOperationId = Uuid.random().toString()))
                        }
                        error.code.isRetriable && attempt < retryDelaysMillis.size -> {
                            delay((retryDelaysMillis[attempt] * (0.5 + random())).toLong())
                            attempt++
                        }
                        else -> {
                            val status = if (error.code == ErrorCode.CONFLICT && error.detail == "VERSION") {
                                DraftStatus.Conflict
                            } else {
                                DraftStatus.Failed
                            }
                            saveDraft(draft.withError(status, error))
                            return@launch
                        }
                    }
                }
            }
        }
    }

    private suspend fun runPipeline(user: String, couple: String, id: String) {
        var draft = _state.value.draft(id) ?: return

        // 1. Upload slots for new photos (idempotent via the stored operation id).
        val needSlots = draft.photos.filter { it.isNew && it.mediaId == null }
        if (needSlots.isNotEmpty()) {
            val op = draft.prepareOperationId ?: Uuid.random().toString()
            if (draft.prepareOperationId == null) draft = saveDraft(draft.copy(prepareOperationId = op))
            val prepared = repository.prepareMedia(draft.id, needSlots.map { MediaSpec(it.mimeType, it.byteSize, it.width, it.height) }, op)
            val byKey = needSlots.map { it.key }.zip(prepared).toMap()
            draft = saveDraft(draft.copy(
                photos = draft.photos.map { p -> byKey[p.key]?.let { p.copy(mediaId = it.id, path = it.path) } ?: p },
                prepareOperationId = null,
            ))
        }

        // 2. Upload each photo once; progress is persisted so a restart skips finished uploads.
        for (photo in draft.photos.filter { it.isNew && !it.uploaded }) {
            val bytes = photos.read(photo.fileName!!)
                ?: throw OurverseException(AppError(ErrorCode.INVALID_INPUT, "PHOTO_FILE_MISSING"))
            repository.upload(photo.path!!, bytes, photo.mimeType)
            draft = saveDraft(draft.copy(photos = draft.photos.map { if (it.key == photo.key) it.copy(uploaded = true) else it }))
        }

        // 3. Publish or update with the same operation id on every retry.
        val mediaIds = draft.photos.map { it.mediaId!! }
        val op = draft.publishOperationId ?: Uuid.random().toString().also { draft = saveDraft(draft.copy(publishOperationId = it)) }
        val entry = if (draft.baseVersion == null) {
            repository.publish(draft.id, draft.title, draft.content, draft.memoryDateIso, mediaIds, op)
        } else {
            val (updated, cleanup) = repository.update(
                draft.id, draft.title, draft.content, draft.memoryDateIso, mediaIds, draft.baseVersion, op,
            )
            removeQuietly(cleanup)
            updated
        }

        if (!inScope(user, couple)) return
        deleteFiles(draft)
        cache.deleteDraft(user, couple, draft.id)
        cache.upsertEntry(user, couple, entry)
        _state.update { s ->
            s.copy(
                drafts = s.drafts.filterNot { it.id == draft.id },
                entries = sorted(s.entries.filterNot { it.id == entry.id } + entry),
            )
        }
        publishing.remove(id)
    }

    private fun editable(id: String, change: (DiaryDraft) -> DiaryDraft) {
        val draft = _state.value.draft(id) ?: return
        if (draft.status == DraftStatus.Publishing) return
        val changed = change(draft)
        if (changed == draft) return
        // Any edit invalidates the pending publish payload, so the next publish uses a fresh operation id.
        saveDraft(changed.copy(publishOperationId = null, status = DraftStatus.Editing, errorCode = null, errorDetail = null))
    }

    private fun saveDraft(draft: DiaryDraft): DiaryDraft {
        val (user, couple) = scopeOrNull() ?: return draft
        val stamped = draft.copy(updatedAtMillis = now())
        cache.saveDraft(user, couple, stamped)
        _state.update { s -> s.copy(drafts = listOf(stamped) + s.drafts.filterNot { it.id == stamped.id }) }
        return stamped
    }

    private suspend fun removeQuietly(paths: List<String>) {
        if (paths.isEmpty()) return
        try {
            repository.removeObjects(paths)
        } catch (_: OurverseException) {
            // Left in the server cleanup queue (private.media_cleanup).
        }
    }

    private fun deleteFiles(draft: DiaryDraft) = draft.photos.mapNotNull { it.fileName }.forEach(photos::delete)

    private fun report(error: AppError, markStale: Boolean) {
        if (error.code == ErrorCode.UNAUTHENTICATED) return // AppController moves to SignedOut.
        val transient = error.code == ErrorCode.NETWORK
        _state.update {
            it.copy(
                stale = it.stale || (markStale && transient),
                // Transient failures show the stale marker instead of an error banner when content is cached.
                error = if (transient && markStale && it.entries.isNotEmpty()) it.error else error,
            )
        }
    }

    private fun DiaryDraft.withError(status: DraftStatus, error: AppError) =
        copy(status = status, errorCode = error.code.name, errorDetail = error.detail)

    private fun launchJob(block: suspend CoroutineScope.() -> Unit) {
        jobs.removeAll { !it.isActive }
        jobs += scope.launch(block = block)
    }

    private fun cancelAll() {
        jobs.forEach { it.cancel() }
        jobs.clear()
        publishing.values.forEach { it.cancel() }
        publishing.clear()
        urlsInFlight.clear()
        heartWanted.clear()
        heartSending.clear()
    }

    private fun scopeOrNull(): Pair<String, String>? {
        val u = userId ?: return null
        val c = coupleId ?: return null
        return u to c
    }

    private fun inScope(user: String, couple: String) = userId == user && coupleId == couple

    private fun today(): LocalDate = LoveCalendar(clock).today(timeZone)

    private fun now(): Long = clock.now().toEpochMilliseconds()

    private fun sorted(entries: List<DiaryEntry>) = entries.sortedWith(
        compareByDescending<DiaryEntry> { it.memoryDateIso }.thenByDescending { it.createdAtIso }.thenByDescending { it.id },
    )

    private companion object {
        val MEDIA_RESET = setOf("MEDIA_EXPIRED", "MEDIA_MISSING")
        const val URL_LIFETIME_MS = 5 * 60_000L
        const val URL_REFRESH_MARGIN_MS = 60_000L
        const val FOREGROUND_REFRESH_MS = 30_000L
    }
}
