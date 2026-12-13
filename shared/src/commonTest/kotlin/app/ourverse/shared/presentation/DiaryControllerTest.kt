package app.ourverse.shared.presentation

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.data.local.DiaryCache
import app.ourverse.shared.domain.diary.DiaryDraft
import app.ourverse.shared.domain.diary.DiaryAuthorFilter
import app.ourverse.shared.domain.diary.DiaryEntry
import app.ourverse.shared.domain.diary.DiaryFilter
import app.ourverse.shared.domain.diary.DiaryMedia
import app.ourverse.shared.domain.diary.DiaryPage
import app.ourverse.shared.domain.diary.DiaryRepository
import app.ourverse.shared.domain.diary.DraftStatus
import app.ourverse.shared.domain.diary.LocalPhoto
import app.ourverse.shared.domain.diary.MediaSpec
import app.ourverse.shared.domain.diary.PreparedMedia
import app.ourverse.shared.platform.DraftPhotoStore
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Clock
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

private const val ME = "user-a"
private const val PARTNER = "user-b"
private const val COUPLE = "couple-1"
private const val TZ = "Asia/Ho_Chi_Minh"

private class TestClock(var now: Instant) : Clock { override fun now() = now }

/** Server double: keeps receipts per operation id like the real RPCs, so retries can be checked. */
private class FakeDiaryRepo : DiaryRepository {
    val entries = mutableListOf<DiaryEntry>()
    val calls = mutableListOf<String>()
    val failures = ArrayDeque<Pair<String, AppError>>()
    val uploaded = mutableMapOf<String, Int>()
    val receipts = mutableMapOf<String, Any>()
    val removed = mutableListOf<String>()
    private var slot = 0

    private fun maybeFail(op: String) {
        if (failures.firstOrNull()?.first == op) throw OurverseException(failures.removeFirst().second)
    }

    override suspend fun list(cursor: String?, limit: Int): DiaryPage {
        calls += "list:${cursor ?: "-"}"
        maybeFail("list")
        val sorted = entries.sortedWith(compareByDescending<DiaryEntry> { it.memoryDateIso }.thenByDescending { it.createdAtIso }.thenByDescending { it.id })
        val start = cursor?.let { c -> sorted.indexOfFirst { it.id == c } + 1 } ?: 0
        val page = sorted.drop(start).take(limit)
        return DiaryPage(page, if (start + limit < sorted.size) page.last().id else null)
    }

    override suspend fun prepareMedia(entryId: String, files: List<MediaSpec>, operationId: String): List<PreparedMedia> {
        calls += "prepare:$operationId"
        @Suppress("UNCHECKED_CAST")
        receipts[operationId]?.let { return it as List<PreparedMedia> }
        maybeFail("prepare")
        return files.map { slot++; PreparedMedia("m$slot", "$COUPLE/$entryId/m$slot") }.also { receipts[operationId] = it }
    }

    override suspend fun upload(path: String, bytes: ByteArray, mimeType: String) {
        calls += "upload:$path"
        maybeFail("upload")
        uploaded[path] = (uploaded[path] ?: 0) + 1
    }

    override suspend fun publish(
        entryId: String, title: String, content: String, memoryDateIso: String, mediaIds: List<String>, operationId: String,
    ): DiaryEntry {
        calls += "publish:$operationId"
        receipts[operationId]?.let { return it as DiaryEntry }
        maybeFail("publish")
        val entry = DiaryEntry(
            id = entryId, authorId = ME, title = title.trim().ifEmpty { null }, content = content.trim(), memoryDateIso = memoryDateIso,
            version = 1, createdAtIso = "2026-12-10T0${entries.size}:00:00Z", updatedAtIso = "x",
            media = mediaIds.mapIndexed { i, id -> DiaryMedia(id, "$COUPLE/$entryId/$id", i, 10, 10, 100, "image/jpeg") },
        )
        entries += entry
        receipts[operationId] = entry
        // Fail *after* the server applied the change (lost response).
        maybeFail("publish-after")
        return entry
    }

    override suspend fun update(
        entryId: String, title: String, content: String, memoryDateIso: String, mediaIds: List<String>,
        expectedVersion: Int, operationId: String,
    ): Pair<DiaryEntry, List<String>> {
        calls += "update:$operationId:$expectedVersion"
        maybeFail("update")
        val current = entries.first { it.id == entryId }
        if (current.version != expectedVersion) throw OurverseException(AppError(ErrorCode.CONFLICT, "VERSION"))
        val removedPaths = current.media.filter { it.id !in mediaIds }.map { it.path }
        val updated = current.copy(
            title = title, content = content, memoryDateIso = memoryDateIso, version = current.version + 1,
            media = mediaIds.mapIndexed { i, id -> DiaryMedia(id, "$COUPLE/$entryId/$id", i, 10, 10, 100, "image/jpeg") },
        )
        entries[entries.indexOf(current)] = updated
        return updated to removedPaths
    }

    override suspend fun delete(entryId: String, expectedVersion: Int, operationId: String): List<String> {
        calls += "delete:$operationId"
        maybeFail("delete")
        val e = entries.first { it.id == entryId }
        entries.remove(e)
        return e.media.map { it.path }
    }

    override suspend fun setReaction(entryId: String, reacted: Boolean) {
        calls += "react:$entryId:$reacted"
        maybeFail("react")
        val i = entries.indexOfFirst { it.id == entryId }
        if (i < 0) throw OurverseException(AppError(ErrorCode.CONFLICT, "DELETED"))
        val others = entries[i].reactedBy.filterNot { it == ME }
        entries[i] = entries[i].copy(reactedBy = if (reacted) others + ME else others)
    }

    override suspend fun removeObjects(paths: List<String>) { removed += paths }

    override suspend fun signedUrls(paths: List<String>): Map<String, String> {
        calls += "sign:${paths.size}"
        return paths.associateWith { "https://signed/$it" }
    }
}

private class MemoryDiaryCache : DiaryCache {
    data class Scope(val user: String, val couple: String)
    val entries = mutableMapOf<Scope, MutableList<DiaryEntry>>()
    val drafts = mutableMapOf<Scope, MutableMap<String, DiaryDraft>>()
    val cursors = mutableMapOf<Scope, String?>()

    override fun entries(userId: String, coupleId: String) = entries[Scope(userId, coupleId)].orEmpty()
        .sortedWith(compareByDescending<DiaryEntry> { it.memoryDateIso }.thenByDescending { it.createdAtIso })
    override fun replaceEntries(userId: String, coupleId: String, entries: List<DiaryEntry>, nextCursor: String?, nowMillis: Long) {
        this.entries[Scope(userId, coupleId)] = entries.toMutableList(); cursors[Scope(userId, coupleId)] = nextCursor
    }
    override fun appendEntries(userId: String, coupleId: String, entries: List<DiaryEntry>, nextCursor: String?) {
        this.entries.getOrPut(Scope(userId, coupleId)) { mutableListOf() } += entries; cursors[Scope(userId, coupleId)] = nextCursor
    }
    override fun upsertEntry(userId: String, coupleId: String, entry: DiaryEntry) {
        val list = entries.getOrPut(Scope(userId, coupleId)) { mutableListOf() }
        list.removeAll { it.id == entry.id }; list += entry
    }
    override fun deleteEntry(userId: String, coupleId: String, entryId: String) {
        entries[Scope(userId, coupleId)]?.removeAll { it.id == entryId }
    }
    override fun nextCursor(userId: String, coupleId: String) = cursors[Scope(userId, coupleId)]
    override fun refreshedAt(userId: String, coupleId: String): Long? = null
    override fun drafts(userId: String, coupleId: String) = drafts[Scope(userId, coupleId)].orEmpty().values.sortedByDescending { it.updatedAtMillis }
    override fun saveDraft(userId: String, coupleId: String, draft: DiaryDraft) {
        drafts.getOrPut(Scope(userId, coupleId)) { mutableMapOf() }[draft.id] = draft
    }
    override fun deleteDraft(userId: String, coupleId: String, draftId: String) { drafts[Scope(userId, coupleId)]?.remove(draftId) }
    override fun purgeOutside(userId: String, coupleId: String): List<DiaryDraft> {
        val keep = Scope(userId, coupleId)
        val dropped = drafts.filterKeys { it != keep }.values.flatMap { it.values }
        entries.keys.retainAll(setOf(keep)); drafts.keys.retainAll(setOf(keep)); cursors.keys.retainAll(setOf(keep))
        return dropped
    }
    override fun purgeAll(): List<DiaryDraft> {
        val dropped = drafts.values.flatMap { it.values }
        entries.clear(); drafts.clear(); cursors.clear()
        return dropped
    }
}

private class MemoryPhotos : DraftPhotoStore {
    val files = mutableMapOf<String, ByteArray>()
    override val directory = "/tmp/drafts"
    override fun read(fileName: String) = files[fileName]
    override fun delete(fileName: String) { files.remove(fileName) }
    override fun deleteAll() = files.clear()
    fun add(name: String): LocalPhoto { files[name] = byteArrayOf(1, 2, 3); return LocalPhoto(name, 1600, 1200, 3, "image/jpeg") }
}

private fun entry(id: String, date: String, author: String = PARTNER, version: Int = 1) =
    DiaryEntry(id, author, null, "text $id", date, version, "2026-12-01T00:00:00Z", "2026-12-01T00:00:00Z")

@OptIn(ExperimentalCoroutinesApi::class)
class DiaryControllerTest {
    private val repo = FakeDiaryRepo()
    private val cache = MemoryDiaryCache()
    private val photos = MemoryPhotos()
    private val clock = TestClock(Instant.parse("2026-12-10T05:00:00Z"))

    private fun TestScope.controller() = DiaryController(
        repository = repo, cache = cache, photos = photos,
        scope = TestScope(StandardTestDispatcher(testScheduler)),
        clock = clock, random = { 0.5 },
    )

    private fun TestScope.bound(): DiaryController = controller().also { it.bind(ME, COUPLE, TZ); advanceUntilIdle() }

    @Test
    fun cachedEntriesShowImmediatelyThenRefreshDropsDeletedOnes() = runTest {
        cache.replaceEntries(ME, COUPLE, listOf(entry("old", "2026-11-01"), entry("gone", "2026-11-02")), null, 0)
        repo.entries += entry("old", "2026-11-01")
        val c = controller()
        c.bind(ME, COUPLE, TZ)
        assertEquals(listOf("gone", "old"), c.state.value.entries.map { it.id }, "offline cache first")
        advanceUntilIdle()
        assertEquals(listOf("old"), c.state.value.entries.map { it.id }, "deleted entry absent after refresh")
        assertEquals("2026-12-10", c.state.value.todayIso)
    }

    @Test
    fun foregroundRebindRefreshesTimelineAtMostEvery30Seconds() = runTest {
        repo.entries += entry("a", "2026-11-01")
        val c = bound()
        repo.entries.clear()  // partner deleted it while we were in the background
        c.bind(ME, COUPLE, TZ); advanceUntilIdle()
        assertEquals(1, repo.calls.count { it.startsWith("list") }, "rebind right after a refresh is throttled")
        clock.now = clock.now + 31.seconds
        c.bind(ME, COUPLE, TZ); advanceUntilIdle()
        assertEquals(2, repo.calls.count { it.startsWith("list") })
        assertTrue(c.state.value.entries.isEmpty(), "entry deleted elsewhere disappears after foreground")
    }

    @Test
    fun refreshRequestedWhileRefreshingRunsOnceMoreAfterwards() = runTest {
        val c = controller()
        c.bind(ME, COUPLE, TZ)   // first refresh in flight
        repo.entries += entry("new", "2026-11-03") // partner posts; a realtime signal arrives meanwhile
        c.refresh()
        advanceUntilIdle()
        assertEquals(2, repo.calls.count { it.startsWith("list") })
        assertEquals(listOf("new"), c.state.value.entries.map { it.id })
    }

    @Test
    fun networkFailureKeepsCacheAndMarksStale() = runTest {
        cache.replaceEntries(ME, COUPLE, listOf(entry("old", "2026-11-01")), null, 0)
        repo.failures += "list" to AppError(ErrorCode.NETWORK)
        val c = bound()
        assertTrue(c.state.value.stale)
        assertNull(c.state.value.error, "cached content shows a stale marker, not an error banner")
        assertEquals(1, c.state.value.entries.size)
    }

    @Test
    fun paginationAppendsInOrder() = runTest {
        repeat(25) { repo.entries += entry("e$it", "2026-11-${(it % 28 + 1).toString().padStart(2, '0')}") }
        val c = bound()
        assertEquals(20, c.state.value.entries.size)
        assertTrue(c.state.value.canLoadMore)
        c.loadMore(); advanceUntilIdle()
        assertEquals(25, c.state.value.entries.map { it.id }.distinct().size)
        assertFalse(c.state.value.canLoadMore)
    }

    @Test
    fun publishWithPhotosRunsPrepareUploadPublishOnce() = runTest {
        val c = bound()
        val id = c.newDraft()
        c.updateDraft(id, " Đà Lạt ", "Chuyến đi", "2026-12-09")
        c.addPhotos(id, listOf(photos.add("a.jpg"), photos.add("b.jpg")))
        c.publish(id); advanceUntilIdle()

        val s = c.state.value
        assertNull(s.draft(id), "draft removed after publish")
        assertEquals(id, s.entries.first().id, "entry id is the draft id")
        assertEquals(listOf("m1", "m2"), s.entries.first().media.map { it.id })
        assertEquals(1, repo.calls.count { it.startsWith("prepare") })
        assertEquals(1, repo.calls.count { it.startsWith("publish") })
        assertEquals(listOf(1, 1), repo.uploaded.values.toList())
        assertTrue(photos.files.isEmpty(), "local draft photos deleted after publish")
        assertTrue(cache.drafts(ME, COUPLE).isEmpty())
        assertEquals(id, cache.entries(ME, COUPLE).first().id)
    }

    @Test
    fun transientFailuresRetryWithSameIdsAndSkipFinishedUploads() = runTest {
        val c = bound()
        val id = c.newDraft()
        c.updateDraft(id, "", "hi", "2026-12-09")
        c.addPhotos(id, listOf(photos.add("a.jpg"), photos.add("b.jpg")))
        repo.failures += "upload" to AppError(ErrorCode.NETWORK) // first photo fails once
        repo.failures += "publish-after" to AppError(ErrorCode.NETWORK) // server applied, response lost
        c.publish(id); advanceUntilIdle()

        val publishOps = repo.calls.filter { it.startsWith("publish") }.distinct()
        assertEquals(1, publishOps.size, "publish retried with the same operation id")
        assertEquals(2, repo.calls.count { it.startsWith("publish") })
        assertEquals(1, repo.entries.size, "no duplicate entry")
        assertEquals(setOf(1), repo.uploaded.values.toSet(), "each photo uploaded exactly once")
        assertNull(c.state.value.draft(id))
    }

    @Test
    fun transientFailuresGiveUpAfterBackoffAndKeepTheDraft() = runTest {
        val c = bound()
        val id = c.newDraft()
        c.updateDraft(id, "", "hi", "2026-12-09")
        repeat(4) { repo.failures += "publish" to AppError(ErrorCode.NETWORK) }
        c.publish(id); advanceUntilIdle()
        val draft = assertNotNull(c.state.value.draft(id))
        assertEquals(DraftStatus.Failed, draft.status)
        assertEquals(ErrorCode.NETWORK, draft.error?.code)
        assertEquals(4, repo.calls.count { it.startsWith("publish") }, "1 try + 3 backoff retries")
        val op = draft.publishOperationId

        c.publish(id); advanceUntilIdle() // manual retry
        assertNull(c.state.value.draft(id))
        assertEquals(op, repo.calls.last().removePrefix("publish:"), "manual retry reuses the operation id")
    }

    @Test
    fun validationAndPermissionErrorsNeverRetry() = runTest {
        val c = bound()
        val empty = c.newDraft()
        c.publish(empty); advanceUntilIdle()
        assertEquals("EMPTY_ENTRY", c.state.value.draft(empty)?.errorDetail)
        assertTrue(repo.calls.none { it.startsWith("publish") })

        val future = c.newDraft()
        c.updateDraft(future, "", "x", "2026-12-11")
        c.publish(future); advanceUntilIdle()
        assertEquals("FUTURE_DATE", c.state.value.draft(future)?.errorDetail, "future in the couple timezone")

        val forbidden = c.newDraft()
        c.updateDraft(forbidden, "", "x", "2026-12-10")
        repo.failures += "publish" to AppError(ErrorCode.FORBIDDEN)
        c.publish(forbidden); advanceUntilIdle()
        assertEquals(DraftStatus.Failed, c.state.value.draft(forbidden)?.status)
        assertEquals(1, repo.calls.count { it.startsWith("publish") })
    }

    @Test
    fun editingADraftInvalidatesThePendingOperationId() = runTest {
        val c = bound()
        val id = c.newDraft()
        c.updateDraft(id, "", "one", "2026-12-09")
        repeat(4) { repo.failures += "publish" to AppError(ErrorCode.NETWORK) }
        c.publish(id); advanceUntilIdle()
        val firstOp = c.state.value.draft(id)?.publishOperationId
        c.updateDraft(id, "", "two", "2026-12-09")
        assertNull(c.state.value.draft(id)?.publishOperationId)
        c.publish(id); advanceUntilIdle()
        assertTrue(repo.calls.last() != "publish:$firstOp")
        assertEquals("two", repo.entries.single().content)
    }

    @Test
    fun expiredUploadSlotsArePreparedAgainOnce() = runTest {
        val c = bound()
        val id = c.newDraft()
        c.updateDraft(id, "", "", "2026-12-09")
        c.addPhotos(id, listOf(photos.add("a.jpg")))
        repo.failures += "publish" to AppError(ErrorCode.INVALID_INPUT, "MEDIA_EXPIRED")
        c.publish(id); advanceUntilIdle()
        assertEquals(2, repo.calls.count { it.startsWith("prepare") }, "fresh slot after expiry")
        assertEquals(listOf("m2"), repo.entries.single().media.map { it.id })
    }

    @Test
    fun editOwnEntryAndVersionConflictPreservesDraft() = runTest {
        repo.entries += entry("mine", "2026-12-01", author = ME).copy(
            media = listOf(DiaryMedia("x1", "$COUPLE/mine/x1", 0, 10, 10, 100, "image/jpeg"),
                DiaryMedia("x2", "$COUPLE/mine/x2", 1, 10, 10, 100, "image/jpeg")),
        )
        repo.entries += entry("theirs", "2026-12-02")
        val c = bound()
        assertNull(c.editEntry("theirs"), "cannot edit the partner's entry")
        val id = assertNotNull(c.editEntry("mine"))
        c.updateDraft(id, "T", "edited", "2026-12-01")
        c.removePhoto(id, "x2")

        // Partner device? No — same author on another device bumps the version first.
        repo.entries[0] = repo.entries[0].copy(version = 2)
        c.publish(id); advanceUntilIdle()
        assertEquals(DraftStatus.Conflict, c.state.value.draft(id)?.status)
        assertEquals("edited", c.state.value.draft(id)?.content, "local changes preserved")

        c.resolveConflict(id, keepMine = true); advanceUntilIdle()
        assertEquals(2, c.state.value.draft(id)?.baseVersion)
        c.publish(id); advanceUntilIdle()
        val updated = c.state.value.entry("mine")!!
        assertEquals(3, updated.version)
        assertEquals(listOf("x1"), updated.media.map { it.id })
        assertEquals(listOf("$COUPLE/mine/x2"), repo.removed, "removed photo cleaned up")
    }

    @Test
    fun conflictReloadDropsTheDraft() = runTest {
        repo.entries += entry("mine", "2026-12-01", author = ME)
        val c = bound()
        val id = c.editEntry("mine")!!
        c.updateDraft(id, "", "edited", "2026-12-01")
        repo.entries[0] = repo.entries[0].copy(version = 5, content = "server")
        c.publish(id); advanceUntilIdle()
        c.resolveConflict(id, keepMine = false); advanceUntilIdle()
        assertNull(c.state.value.draft(id))
        assertEquals("server", c.state.value.entry("mine")?.content)
    }

    @Test
    fun deleteRemovesEntryAndCleansUp() = runTest {
        repo.entries += entry("mine", "2026-12-01", author = ME).copy(media = listOf(DiaryMedia("x1", "p/x1", 0, 1, 1, 1, "image/jpeg")))
        val c = bound()
        c.delete("mine"); advanceUntilIdle()
        assertNull(c.state.value.entry("mine"))
        assertTrue(cache.entries(ME, COUPLE).isEmpty())
        assertEquals(listOf("p/x1"), repo.removed)
    }

    @Test
    fun draftsSurviveRestartAndInterruptedPublishResumes() = runTest {
        val first = bound()
        val kept = first.newDraft()
        first.updateDraft(kept, "", "keep me", "2026-12-09")
        val sending = first.newDraft()
        first.updateDraft(sending, "", "send me", "2026-12-09")
        // Simulate process death mid-publish: the draft was persisted as Publishing.
        cache.saveDraft(ME, COUPLE, cache.drafts(ME, COUPLE).first { it.id == sending }
            .copy(status = DraftStatus.Publishing, publishOperationId = "op-1"))

        val restarted = bound()
        assertEquals("keep me", restarted.state.value.draft(kept)?.content)
        assertNull(restarted.state.value.draft(sending), "interrupted publish resumed and finished")
        assertEquals("publish:op-1", repo.calls.last { it.startsWith("publish") })
    }

    @Test
    fun scopeChangesPurgeOtherUsersAndCouples() = runTest {
        val c = bound()
        val id = c.newDraft()
        c.addPhotos(id, listOf(photos.add("a.jpg")))
        repo.entries += entry("e1", "2026-12-01")
        c.refresh(); advanceUntilIdle()

        c.bind(ME, "couple-2", TZ); advanceUntilIdle()
        assertTrue(c.state.value.drafts.isEmpty())
        assertTrue(cache.drafts(ME, COUPLE).isEmpty(), "old couple's drafts purged")
        assertTrue(cache.entries(ME, COUPLE).isEmpty(), "old couple's entries purged")
        assertTrue(photos.files.isEmpty(), "old draft photo files deleted")

        c.bind(null, null, null)
        assertTrue(cache.entries.isEmpty() && cache.drafts.isEmpty())
        assertEquals(DiaryUiState(), c.state.value)
    }

    @Test
    fun photoLimitIsNine() = runTest {
        val c = bound()
        val id = c.newDraft()
        c.addPhotos(id, (1..11).map { photos.add("p$it.jpg") })
        assertEquals(9, c.state.value.draft(id)?.photos?.size)
        assertEquals(9, photos.files.size, "overflow files deleted")
    }

    @Test
    fun signedUrlsAreFetchedOnceUntilNearExpiry() = runTest {
        val c = bound()
        c.requestMedia(listOf("p1", "p2")); advanceUntilIdle()
        c.requestMedia(listOf("p1", "p2")); advanceUntilIdle()
        assertEquals(1, repo.calls.count { it.startsWith("sign") })
        assertEquals("https://signed/p1", c.state.value.mediaUrls["p1"])
        clock.now = Instant.parse("2026-12-10T05:04:30Z")
        c.requestMedia(listOf("p1")); advanceUntilIdle()
        assertEquals(2, repo.calls.count { it.startsWith("sign") }, "refreshed when under a minute left")
    }

    // ---- reactions (P1)

    @Test
    fun heartOnPartnerEntryShowsAtOnceAndReachesServerAndCache() = runTest {
        repo.entries += entry("p1", "2026-12-01")
        val c = bound()
        c.toggleHeart("p1")
        assertEquals(listOf(ME), c.state.value.entry("p1")?.reactedBy, "optimistic before the request completes")
        advanceUntilIdle()
        assertEquals(listOf("react:p1:true"), repo.calls.filter { it.startsWith("react") })
        assertEquals(listOf(ME), repo.entries.single().reactedBy)
        assertEquals(listOf(ME), cache.entries(ME, COUPLE).single().reactedBy, "cached for offline launch")
        c.toggleHeart("p1"); advanceUntilIdle()
        assertEquals(emptyList(), c.state.value.entry("p1")?.reactedBy)
        assertEquals(emptyList(), repo.entries.single().reactedBy)
    }

    @Test
    fun ownEntriesCannotBeHearted() = runTest {
        repo.entries += entry("mine", "2026-12-01", author = ME)
        val c = bound()
        c.toggleHeart("mine"); advanceUntilIdle()
        assertTrue(repo.calls.none { it.startsWith("react") })
        assertEquals(emptyList(), c.state.value.entry("mine")?.reactedBy)
    }

    @Test
    fun rapidTapsEndWhereTheUserLeftIt() = runTest {
        repo.entries += entry("p1", "2026-12-01")
        val c = bound()
        repeat(3) { c.toggleHeart("p1") }   // on, off, on before any request runs
        advanceUntilIdle()
        assertEquals(listOf("react:p1:true"), repo.calls.filter { it.startsWith("react") }, "one request with the final state")
        assertEquals(listOf(ME), repo.entries.single().reactedBy)
        repeat(2) { c.toggleHeart("p1") }   // off, on
        advanceUntilIdle()
        assertEquals(listOf(ME), c.state.value.entry("p1")?.reactedBy)
        assertEquals(listOf(ME), repo.entries.single().reactedBy)
    }

    @Test
    fun failedHeartRevertsAndShowsError() = runTest {
        repo.entries += entry("p1", "2026-12-01")
        val c = bound()
        repo.failures += "react" to AppError(ErrorCode.NETWORK)
        c.toggleHeart("p1"); advanceUntilIdle()
        assertEquals(emptyList(), c.state.value.entry("p1")?.reactedBy, "back to the confirmed state")
        assertEquals(emptyList(), cache.entries(ME, COUPLE).single().reactedBy)
        assertEquals(ErrorCode.NETWORK, c.state.value.error?.code)
    }

    @Test
    fun heartOnEntryDeletedMeanwhileReloadsTimeline() = runTest {
        repo.entries += entry("p1", "2026-12-01")
        val c = bound()
        repo.entries.clear()   // partner deleted it; no signal yet
        c.toggleHeart("p1"); advanceUntilIdle()
        assertNull(c.state.value.entry("p1"), "conflict triggers a refresh that drops the entry")
        assertNull(c.state.value.error, "nothing to fix for the user, so no banner")
    }

    // ---- filters (P1, D-013)

    @Test
    fun filtersNarrowTheTimelineByAuthorPhotosAndHearts() = runTest {
        repo.entries += entry("mine", "2026-12-03", author = ME)
        repo.entries += entry("photo", "2026-12-02").copy(
            media = listOf(DiaryMedia("m", "$COUPLE/photo/m", 0, 10, 10, 100, "image/jpeg")),
        )
        repo.entries += entry("loved", "2026-12-01").copy(reactedBy = listOf(ME))
        val c = bound()
        fun visible() = c.state.value.visibleEntries.map { it.id }

        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Mine))
        assertEquals(listOf("mine"), visible())
        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Partner))
        assertEquals(listOf("photo", "loved"), visible())
        c.setFilter(DiaryFilter(withPhotos = true))
        assertEquals(listOf("photo"), visible())
        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Mine, hearted = true))
        assertEquals(emptyList(), visible(), "filters combine")
        assertEquals(3, c.state.value.entries.size, "the full timeline stays intact (Home reads it)")

        c.setFilter(DiaryFilter(hearted = true))
        c.toggleHeart("loved"); advanceUntilIdle()
        assertEquals(emptyList(), visible(), "an entry leaves the hearted filter once its heart is removed")

        c.setFilter(DiaryFilter.None)
        assertEquals(listOf("mine", "photo", "loved"), visible())
        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Mine))
        c.bind(PARTNER, COUPLE, TZ); advanceUntilIdle()
        assertEquals(DiaryFilter.None, c.state.value.filter, "a new scope starts unfiltered")
    }

    @Test
    fun sparseFilterPagesBackUntilAPageOfMatchesOrTheEnd() = runTest {
        repeat(45) { repo.entries += entry("p$it", "2026-11-${(it % 28 + 1).toString().padStart(2, '0')}") }
        repo.entries += entry("m1", "2026-01-02", author = ME)
        repo.entries += entry("m2", "2026-01-01", author = ME)
        val c = bound()
        assertEquals(1, repo.calls.count { it.startsWith("list") })

        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Mine)); advanceUntilIdle()
        assertEquals(listOf("m1", "m2"), c.state.value.visibleEntries.map { it.id })
        assertFalse(c.state.value.canLoadMore)
        assertEquals(3, repo.calls.count { it.startsWith("list") }, "pages fetched until the timeline ended")

        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Partner)); advanceUntilIdle()
        assertEquals(3, repo.calls.count { it.startsWith("list") }, "nothing left to fetch")
    }

    @Test
    fun filterStopsPagingWhenEnoughMatchesAreShown() = runTest {
        repeat(45) { repo.entries += entry("p$it", "2026-11-${(it % 28 + 1).toString().padStart(2, '0')}") }
        val c = bound()
        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Partner)); advanceUntilIdle()
        assertEquals(1, repo.calls.count { it.startsWith("list") }, "the first page already fills the screen")
        assertTrue(c.state.value.canLoadMore)
    }

    @Test
    fun filterWorksOfflineOnTheCacheWithoutRetryingInALoop() = runTest {
        cache.replaceEntries(ME, COUPLE, listOf(entry("p", "2026-11-02"), entry("m", "2026-11-01", author = ME)), "m", 0)
        repo.failures += "list" to AppError(ErrorCode.NETWORK)
        repo.failures += "list" to AppError(ErrorCode.NETWORK)
        val c = bound()
        assertTrue(c.state.value.stale)
        c.setFilter(DiaryFilter(author = DiaryAuthorFilter.Mine)); advanceUntilIdle()
        assertEquals(listOf("m"), c.state.value.visibleEntries.map { it.id })
        assertEquals(2, repo.calls.count { it.startsWith("list") }, "one refresh, one failed page, then it waits")
        assertFalse(c.state.value.loadingMore)
    }
}
