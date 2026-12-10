package app.ourverse.shared.platform

/**
 * App-private folder holding processed draft photos (DIA-03: drafts survive restart). Native code writes
 * the processed JPEG into [directory]; shared code reads it for upload and deletes it when the draft is
 * published, discarded or purged. Drafts store only file names, because the iOS container path can change.
 */
interface DraftPhotoStore {
    val directory: String
    fun read(fileName: String): ByteArray?
    fun delete(fileName: String)
    fun deleteAll()
}
