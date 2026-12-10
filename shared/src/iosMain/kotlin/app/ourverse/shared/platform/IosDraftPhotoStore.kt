package app.ourverse.shared.platform

import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSApplicationSupportDirectory
import platform.Foundation.NSData
import platform.Foundation.NSFileManager
import platform.Foundation.NSURL
import platform.Foundation.NSURLIsExcludedFromBackupKey
import platform.Foundation.NSUserDomainMask
import platform.Foundation.dataWithContentsOfFile
import platform.posix.memcpy

/** Application Support/diary-drafts, excluded from iCloud backup. */
@OptIn(ExperimentalForeignApi::class, BetaInteropApi::class)
class IosDraftPhotoStore : DraftPhotoStore {
    private val fm = NSFileManager.defaultManager
    override val directory: String

    init {
        val base = fm.URLsForDirectory(NSApplicationSupportDirectory, NSUserDomainMask).first() as NSURL
        val dir = base.URLByAppendingPathComponent("diary-drafts", isDirectory = true)!!
        fm.createDirectoryAtURL(dir, withIntermediateDirectories = true, attributes = null, error = null)
        dir.setResourceValue(true, forKey = NSURLIsExcludedFromBackupKey, error = null)
        directory = dir.path!!
    }

    override fun read(fileName: String): ByteArray? {
        val path = pathOf(fileName) ?: return null
        val data = NSData.dataWithContentsOfFile(path) ?: return null
        val size = data.length.toInt()
        if (size == 0) return ByteArray(0)
        return ByteArray(size).also { bytes -> bytes.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) } }
    }

    override fun delete(fileName: String) {
        pathOf(fileName)?.let { fm.removeItemAtPath(it, error = null) }
    }

    override fun deleteAll() {
        fm.contentsOfDirectoryAtPath(directory, error = null)?.forEach { name ->
            fm.removeItemAtPath("$directory/$name", error = null)
        }
    }

    private fun pathOf(name: String): String? =
        name.takeIf { it.isNotBlank() && '/' !in it && it != ".." }?.let { "$directory/$it" }
}
