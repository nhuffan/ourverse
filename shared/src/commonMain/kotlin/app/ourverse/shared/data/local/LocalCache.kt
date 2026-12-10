package app.ourverse.shared.data.local

import app.ourverse.shared.domain.diary.DiaryDraft
import app.ourverse.shared.domain.diary.DiaryEntry
import app.ourverse.shared.domain.model.Bootstrap
import app.ourverse.shared.domain.question.DailyQuestion
import kotlinx.serialization.json.Json

/** Diary cache scoped to (user, couple). Implementations must never return rows of another scope. */
interface DiaryCache {
    fun entries(userId: String, coupleId: String): List<DiaryEntry>
    /** Full invalidation (refresh of the first page): deleted entries disappear. */
    fun replaceEntries(userId: String, coupleId: String, entries: List<DiaryEntry>, nextCursor: String?, nowMillis: Long)
    fun appendEntries(userId: String, coupleId: String, entries: List<DiaryEntry>, nextCursor: String?)
    fun upsertEntry(userId: String, coupleId: String, entry: DiaryEntry)
    fun deleteEntry(userId: String, coupleId: String, entryId: String)
    fun nextCursor(userId: String, coupleId: String): String?
    fun refreshedAt(userId: String, coupleId: String): Long?

    fun drafts(userId: String, coupleId: String): List<DiaryDraft>
    fun saveDraft(userId: String, coupleId: String, draft: DiaryDraft)
    fun deleteDraft(userId: String, coupleId: String, draftId: String)

    /** Drops every row outside (user, couple); returns the dropped drafts so their files can be deleted. */
    fun purgeOutside(userId: String, coupleId: String): List<DiaryDraft>
    fun purgeAll(): List<DiaryDraft>
}

/** Last get_bootstrap per user, used only when the network is unavailable (shown as stale). */
interface BootstrapCache {
    fun loadBootstrap(userId: String): Bootstrap?
    fun saveBootstrap(userId: String, bootstrap: Bootstrap)
    fun purgeBootstrapExcept(userId: String)
}

/** Daily question days (today + history) scoped to (user, couple), newest first. */
interface QuestionCache {
    fun questionDays(userId: String, coupleId: String): List<DailyQuestion>
    /** Replaces the cached history (first page refresh) so deleted/out-of-range days disappear. */
    fun replaceQuestionDays(userId: String, coupleId: String, days: List<DailyQuestion>)
    fun upsertQuestionDays(userId: String, coupleId: String, days: List<DailyQuestion>)
    fun purgeQuestionsOutside(userId: String, coupleId: String)
    fun purgeAllQuestions()
}

private val json = Json { ignoreUnknownKeys = true }

/** SQLDelight implementation of both caches. */
class SqlCache(database: LocalDatabase) : DiaryCache, BootstrapCache, QuestionCache {
    private val q = database.db.cacheQueries
    private val qq = database.db.questionsQueries

    override fun questionDays(userId: String, coupleId: String): List<DailyQuestion> =
        qq.questionDays(userId, coupleId).executeAsList().mapNotNull { decode<DailyQuestion>(it) }

    override fun replaceQuestionDays(userId: String, coupleId: String, days: List<DailyQuestion>) = qq.transaction {
        qq.clearQuestionDays(userId, coupleId)
        days.forEach { putDay(userId, coupleId, it) }
    }

    override fun upsertQuestionDays(userId: String, coupleId: String, days: List<DailyQuestion>) = qq.transaction {
        days.forEach { putDay(userId, coupleId, it) }
    }

    override fun purgeQuestionsOutside(userId: String, coupleId: String) {
        qq.purgeQuestionDaysOutsideScope(userId, coupleId)
    }

    override fun purgeAllQuestions() {
        qq.purgeAllQuestionDays()
    }

    private fun putDay(userId: String, coupleId: String, day: DailyQuestion) {
        qq.upsertQuestionDay(userId, coupleId, day.id, day.localDateIso, json.encodeToString(DailyQuestion.serializer(), day))
    }

    override fun entries(userId: String, coupleId: String): List<DiaryEntry> =
        q.entries(userId, coupleId).executeAsList().mapNotNull { decode<DiaryEntry>(it) }

    override fun replaceEntries(userId: String, coupleId: String, entries: List<DiaryEntry>, nextCursor: String?, nowMillis: Long) =
        q.transaction {
            q.clearEntries(userId, coupleId)
            entries.forEach { put(userId, coupleId, it) }
            q.upsertMeta(userId, coupleId, nextCursor, nowMillis)
        }

    override fun appendEntries(userId: String, coupleId: String, entries: List<DiaryEntry>, nextCursor: String?) =
        q.transaction {
            entries.forEach { put(userId, coupleId, it) }
            val refreshed = q.meta(userId, coupleId).executeAsOneOrNull()?.refreshed_at ?: 0L
            q.upsertMeta(userId, coupleId, nextCursor, refreshed)
        }

    override fun upsertEntry(userId: String, coupleId: String, entry: DiaryEntry) {
        put(userId, coupleId, entry)
    }

    override fun deleteEntry(userId: String, coupleId: String, entryId: String) {
        q.deleteEntry(userId, coupleId, entryId)
    }

    override fun nextCursor(userId: String, coupleId: String): String? =
        q.meta(userId, coupleId).executeAsOneOrNull()?.next_cursor

    override fun refreshedAt(userId: String, coupleId: String): Long? =
        q.meta(userId, coupleId).executeAsOneOrNull()?.refreshed_at

    override fun drafts(userId: String, coupleId: String): List<DiaryDraft> =
        q.drafts(userId, coupleId).executeAsList().mapNotNull { decode<DiaryDraft>(it) }

    override fun saveDraft(userId: String, coupleId: String, draft: DiaryDraft) {
        q.upsertDraft(userId, coupleId, draft.id, draft.updatedAtMillis, json.encodeToString(DiaryDraft.serializer(), draft))
    }

    override fun deleteDraft(userId: String, coupleId: String, draftId: String) {
        q.deleteDraft(userId, coupleId, draftId)
    }

    override fun purgeOutside(userId: String, coupleId: String): List<DiaryDraft> = q.transactionWithResult {
        val dropped = q.draftsOutsideScope(userId, coupleId).executeAsList().mapNotNull { decode<DiaryDraft>(it) }
        q.purgeEntriesOutsideScope(userId, coupleId)
        q.purgeDraftsOutsideScope(userId, coupleId)
        q.purgeMetaOutsideScope(userId, coupleId)
        dropped
    }

    override fun purgeAll(): List<DiaryDraft> = q.transactionWithResult {
        val dropped = q.allDrafts().executeAsList().mapNotNull { decode<DiaryDraft>(it) }
        q.purgeAllEntries()
        q.purgeAllDrafts()
        q.purgeAllMeta()
        q.purgeAllBootstrap()
        dropped
    }

    override fun loadBootstrap(userId: String): Bootstrap? =
        q.bootstrapFor(userId).executeAsOneOrNull()?.let { decode<Bootstrap>(it) }

    override fun saveBootstrap(userId: String, bootstrap: Bootstrap) {
        q.saveBootstrap(userId, json.encodeToString(Bootstrap.serializer(), bootstrap))
    }

    override fun purgeBootstrapExcept(userId: String) {
        q.purgeBootstrapExcept(userId)
    }

    private fun put(userId: String, coupleId: String, entry: DiaryEntry) {
        q.upsertEntry(
        userId, coupleId, entry.id, entry.memoryDateIso, entry.createdAtIso, json.encodeToString(DiaryEntry.serializer(), entry),
        )
    }

    private inline fun <reified T> decode(raw: String): T? = runCatching { json.decodeFromString<T>(raw) }.getOrNull()
}
