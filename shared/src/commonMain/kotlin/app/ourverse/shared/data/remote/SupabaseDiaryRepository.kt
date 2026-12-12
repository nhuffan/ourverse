package app.ourverse.shared.data.remote

import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.domain.diary.DiaryEntry
import app.ourverse.shared.domain.diary.DiaryPage
import app.ourverse.shared.domain.diary.DiaryRepository
import app.ourverse.shared.domain.diary.MediaSpec
import app.ourverse.shared.domain.diary.PreparedMedia
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.storage.storage
import io.ktor.http.ContentType
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlin.time.Duration.Companion.minutes

private val json = Json { ignoreUnknownKeys = true }

@Serializable
private data class DiaryPageDto(val entries: List<DiaryEntry>, @SerialName("next_cursor") val nextCursor: String? = null)

@Serializable
private data class PreparedDto(val media: List<PreparedItem>) {
    @Serializable
    data class PreparedItem(val id: String, val path: String)
}

@Serializable
private data class EntryEnvelopeDto(
    val entry: DiaryEntry,
    @SerialName("cleanup_paths") val cleanupPaths: List<String> = emptyList(),
)

@Serializable
private data class DeleteResultDto(@SerialName("cleanup_paths") val cleanupPaths: List<String> = emptyList())

class SupabaseDiaryRepository(private val client: SupabaseClient, private val supabaseUrl: String) : DiaryRepository {
    private val bucket get() = client.storage.from(BUCKET)

    override suspend fun list(cursor: String?, limit: Int): DiaryPage =
        rpc<DiaryPageDto>("list_diary", buildJsonObject {
            put("p_cursor", cursor)
            put("p_limit", limit)
        }).let { DiaryPage(it.entries, it.nextCursor) }

    override suspend fun prepareMedia(entryId: String, files: List<MediaSpec>, operationId: String): List<PreparedMedia> =
        rpc<PreparedDto>("prepare_diary_media", buildJsonObject {
            put("p_entry_id", entryId)
            putJsonArray("p_files") {
                files.forEach { f ->
                    addJsonObject {
                        put("mime_type", f.mimeType)
                        put("byte_size", f.byteSize)
                        put("width", f.width)
                        put("height", f.height)
                    }
                }
            }
            put("p_operation_id", operationId)
        }).media.map { PreparedMedia(it.id, it.path) }

    override suspend fun upload(path: String, bytes: ByteArray, mimeType: String) {
        try {
            remote {
                bucket.upload(path, bytes) {
                    upsert = false
                    contentType = ContentType.parse(mimeType)
                }
            }
        } catch (e: OurverseException) {
            // A retry after a lost response: the object is already there, which is what we wanted.
            val cause = e.cause
            if (cause is RestException && cause.isDuplicate()) return
            throw e
        }
    }

    override suspend fun publish(
        entryId: String, title: String, content: String, memoryDateIso: String, mediaIds: List<String>, operationId: String,
    ): DiaryEntry = rpc<EntryEnvelopeDto>("publish_diary", buildJsonObject {
        put("p_entry_id", entryId)
        put("p_title", title)
        put("p_content", content)
        put("p_memory_date", memoryDateIso)
        putJsonArray("p_media_ids") { mediaIds.forEach { add(it) } }
        put("p_operation_id", operationId)
    }).entry

    override suspend fun update(
        entryId: String, title: String, content: String, memoryDateIso: String, mediaIds: List<String>,
        expectedVersion: Int, operationId: String,
    ): Pair<DiaryEntry, List<String>> = rpc<EntryEnvelopeDto>("update_diary", buildJsonObject {
        put("p_entry_id", entryId)
        put("p_title", title)
        put("p_content", content)
        put("p_memory_date", memoryDateIso)
        putJsonArray("p_media_ids") { mediaIds.forEach { add(it) } }
        put("p_expected_version", expectedVersion)
        put("p_operation_id", operationId)
    }).let { it.entry to it.cleanupPaths }

    override suspend fun delete(entryId: String, expectedVersion: Int, operationId: String): List<String> =
        rpc<DeleteResultDto>("delete_diary", buildJsonObject {
            put("p_entry_id", entryId)
            put("p_expected_version", expectedVersion)
            put("p_operation_id", operationId)
        }).cleanupPaths

    override suspend fun setReaction(entryId: String, reacted: Boolean) {
        remote {
            client.postgrest.rpc("set_diary_reaction", buildJsonObject {
                put("p_entry_id", entryId)
                put("p_reacted", reacted)
            })
        }
    }

    override suspend fun removeObjects(paths: List<String>) {
        if (paths.isNotEmpty()) remote { bucket.delete(paths) }
    }

    override suspend fun signedUrls(paths: List<String>): Map<String, String> {
        if (paths.isEmpty()) return emptyMap()
        return remote { bucket.createSignedUrls(5.minutes, paths) }
            .filter { it.error == null && it.signedURL.isNotBlank() }
            .associate { it.path to absolute(it.signedURL) }
    }

    /** Storage may answer with a path relative to /storage/v1. */
    private fun absolute(url: String): String = when {
        url.startsWith("http") -> url
        else -> supabaseUrl.trimEnd('/') + "/storage/v1/" + url.trimStart('/')
    }

    private suspend inline fun <reified T> rpc(name: String, params: JsonObject): T =
        remote { json.decodeFromString<T>(client.postgrest.rpc(name, params).data) }

    private suspend inline fun <T> remote(block: () -> T): T =
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: OurverseException) {
            throw e
        } catch (e: Throwable) {
            throw OurverseException(mapThrowable(e), e)
        }

    private fun RestException.isDuplicate(): Boolean =
        statusCode == 409 || listOf(error, description.orEmpty()).any { it.contains("Duplicate", true) || it.contains("already exists", true) }

    companion object {
        const val BUCKET = "diary-media"
    }
}
