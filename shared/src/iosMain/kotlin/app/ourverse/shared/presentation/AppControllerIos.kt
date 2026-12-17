package app.ourverse.shared.presentation

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSData
import platform.posix.memcpy

/** Swift bridge for [AppController.setAvatar]: the cropped JPEG arrives as Data. */
@OptIn(ExperimentalForeignApi::class)
fun AppController.setAvatarData(data: NSData) {
    val size = data.length.toInt()
    val bytes = ByteArray(size)
    if (size > 0) bytes.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) }
    setAvatar(bytes)
}
