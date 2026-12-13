package app.ourverse.shared.domain.diary

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import kotlinx.datetime.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Published photo; [path] is the private object path couple_id/entry_id/media_id (never a public URL). */
@Serializable
data class DiaryMedia(
    val id: String,
    val path: String,
    @SerialName("sort_order") val sortOrder: Int,
    val width: Int,
    val height: Int,
    @SerialName("byte_size") val byteSize: Int,
    @SerialName("mime_type") val mimeType: String,
)

/** Published entry exactly as list_diary / publish_diary return it (also the cache format). */
@Serializable
data class DiaryEntry(
    val id: String,
    @SerialName("author_id") val authorId: String,
    val title: String? = null,
    val content: String = "",
    @SerialName("memory_date") val memoryDateIso: String,
    val version: Int,
    @SerialName("created_at") val createdAtIso: String,
    @SerialName("updated_at") val updatedAtIso: String,
    val media: List<DiaryMedia> = emptyList(),
    /** Users who left a heart on this entry (only ever the partner; D-012). */
    @SerialName("reacted_by") val reactedBy: List<String> = emptyList(),
)

/** Whose entries a [DiaryFilter] keeps. */
enum class DiaryAuthorFilter { All, Mine, Partner }

/**
 * P1 timeline filter (D-013). Applied on device to the cached timeline; the controller pages further back
 * until a page of matches is shown or the timeline ends, so filters also work offline.
 */
data class DiaryFilter(
    val author: DiaryAuthorFilter = DiaryAuthorFilter.All,
    val withPhotos: Boolean = false,
    val hearted: Boolean = false,
) {
    val isActive: Boolean get() = this != None

    fun matches(entry: DiaryEntry, myUserId: String?): Boolean {
        val mine = entry.authorId == myUserId
        return when (author) {
            DiaryAuthorFilter.All -> true
            DiaryAuthorFilter.Mine -> mine
            DiaryAuthorFilter.Partner -> !mine
        } && (!withPhotos || entry.media.isNotEmpty()) && (!hearted || entry.reactedBy.isNotEmpty())
    }

    companion object {
        val None = DiaryFilter()
    }
}

data class DiaryPage(val entries: List<DiaryEntry>, val nextCursor: String?)

/** A photo already processed on device (≤1600 px, JPEG/PNG, EXIF stripped) and stored in the draft folder. */
data class LocalPhoto(
    /** File name inside [app.ourverse.shared.platform.DraftPhotoStore.directory]. */
    val fileName: String,
    val width: Int,
    val height: Int,
    val byteSize: Int,
    val mimeType: String,
)

@Serializable
data class DraftPhoto(
    /** Stable UI key. */
    val key: String,
    /** Local file for a new photo; null for a photo already published on the entry. */
    val fileName: String? = null,
    /** Server media id: existing media, or an upload slot from prepare_diary_media. */
    val mediaId: String? = null,
    val path: String? = null,
    val width: Int,
    val height: Int,
    val byteSize: Int,
    val mimeType: String,
    val uploaded: Boolean = false,
) {
    val isNew: Boolean get() = fileName != null
}

enum class DraftStatus { Editing, Publishing, Failed, Conflict }

/**
 * DIA-03 local draft. Survives process restart (SQLDelight + files). [id] is the entry id: random for a
 * new entry, the entry's id when editing ([baseVersion] set). Operation ids are kept until the server
 * answers definitively so retries never duplicate (spec §6/§8).
 */
@Serializable
data class DiaryDraft(
    val id: String,
    val baseVersion: Int? = null,
    val title: String = "",
    val content: String = "",
    val memoryDateIso: String,
    val photos: List<DraftPhoto> = emptyList(),
    val prepareOperationId: String? = null,
    val publishOperationId: String? = null,
    val updatedAtMillis: Long = 0,
    val status: DraftStatus = DraftStatus.Editing,
    val errorCode: String? = null,
    val errorDetail: String? = null,
) {
    val isEdit: Boolean get() = baseVersion != null
    val error: AppError? get() = errorCode?.let { AppError(ErrorCode.fromServer(it), errorDetail) }
}

/** Same limits as the server (supabase/migrations/20261210120000_diary.sql); the server stays authoritative. */
object DiaryRules {
    const val MAX_TITLE = 120
    const val MAX_CONTENT = 5000
    const val MAX_PHOTOS = 9
    const val MAX_EDGE = 1600
    const val TARGET_BYTES = 1_000_000
    const val MAX_BYTES = 2 * 1024 * 1024
    const val PAGE_SIZE = 20

    fun validate(title: String, content: String, memoryDateIso: String, photoCount: Int, today: LocalDate): AppError? {
        val date = runCatching { LocalDate.parse(memoryDateIso) }.getOrNull()
            ?: return AppError(ErrorCode.INVALID_INPUT, "DATE")
        return when {
            title.trim().length > MAX_TITLE -> AppError(ErrorCode.INVALID_INPUT, "TITLE_LENGTH")
            content.trim().length > MAX_CONTENT -> AppError(ErrorCode.INVALID_INPUT, "CONTENT_LENGTH")
            photoCount > MAX_PHOTOS -> AppError(ErrorCode.INVALID_INPUT, "TOO_MANY_MEDIA")
            content.isBlank() && photoCount == 0 -> AppError(ErrorCode.INVALID_INPUT, "EMPTY_ENTRY")
            date > today -> AppError(ErrorCode.INVALID_INPUT, "FUTURE_DATE")
            date < LocalDate(1900, 1, 1) -> AppError(ErrorCode.INVALID_INPUT, "DATE")
            else -> null
        }
    }
}
