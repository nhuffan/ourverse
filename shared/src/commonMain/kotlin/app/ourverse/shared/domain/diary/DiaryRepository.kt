package app.ourverse.shared.domain.diary

/** Upload slot handed out by prepare_diary_media. */
data class PreparedMedia(val id: String, val path: String)

data class MediaSpec(val mimeType: String, val byteSize: Int, val width: Int, val height: Int)

/**
 * Diary remote operations (spec §6). Implementations throw [app.ourverse.shared.core.OurverseException].
 * Mutations take an operation id that callers reuse on retry.
 */
interface DiaryRepository {
    suspend fun list(cursor: String?, limit: Int): DiaryPage
    suspend fun prepareMedia(entryId: String, files: List<MediaSpec>, operationId: String): List<PreparedMedia>

    /** Upload into a prepared private path. An object that already exists counts as uploaded. */
    suspend fun upload(path: String, bytes: ByteArray, mimeType: String)

    suspend fun publish(
        entryId: String, title: String, content: String, memoryDateIso: String, mediaIds: List<String>, operationId: String,
    ): DiaryEntry

    /** Returns the updated entry and object paths the server queued for cleanup. */
    suspend fun update(
        entryId: String, title: String, content: String, memoryDateIso: String, mediaIds: List<String>,
        expectedVersion: Int, operationId: String,
    ): Pair<DiaryEntry, List<String>>

    /** Returns object paths queued for cleanup. */
    suspend fun delete(entryId: String, expectedVersion: Int, operationId: String): List<String>

    /** Idempotent: sets (not toggles) the caller's heart on a partner's entry. */
    suspend fun setReaction(entryId: String, reacted: Boolean)

    /** Best effort; the server keeps a cleanup queue for anything left behind. */
    suspend fun removeObjects(paths: List<String>)

    /** Short-lived (5 min) signed URLs for private objects, keyed by path. */
    suspend fun signedUrls(paths: List<String>): Map<String, String>
}
