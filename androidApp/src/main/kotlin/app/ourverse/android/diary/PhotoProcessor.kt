package app.ourverse.android.diary

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import app.ourverse.shared.domain.diary.DiaryRules
import app.ourverse.shared.domain.diary.LocalPhoto
import java.io.File
import java.util.UUID
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Spec §8 photo pipeline (mirrors iOS `PhotoProcessor`): longest edge ≤ 1600 px, EXIF orientation baked
 * into the pixels, re-encoded as JPEG. `Bitmap.compress` writes no metadata, so EXIF/GPS never leave the
 * device. Aims for ≤ 1 MB with a hard cap of 2 MB. Call off the main thread.
 */
object PhotoProcessor {
    class Failure(message: String) : Exception(message)

    private val QUALITIES = intArrayOf(82, 72, 62, 52, 42)

    fun process(resolver: ContentResolver, uri: Uri, directory: File): LocalPhoto {
        val image = decodeUpright(resolver, uri, DiaryRules.MAX_EDGE)
        var jpeg: ByteArray? = null
        for (quality in QUALITIES) {
            jpeg = java.io.ByteArrayOutputStream().use { out ->
                if (!image.compress(Bitmap.CompressFormat.JPEG, quality, out)) throw Failure("encode")
                out.toByteArray()
            }
            if (jpeg.size <= DiaryRules.TARGET_BYTES) break
        }
        val bytes = jpeg?.takeIf { it.size <= DiaryRules.MAX_BYTES } ?: throw Failure("too large")

        val name = UUID.randomUUID().toString() + ".jpg"
        val file = File(directory, name)
        val tmp = File(directory, "$name.tmp")
        tmp.writeBytes(bytes)
        if (!tmp.renameTo(file)) { tmp.delete(); throw Failure("write") }
        val result = LocalPhoto(name, image.width, image.height, bytes.size, "image/jpeg")
        image.recycle()
        return result
    }

    /**
     * Decodes [uri] with its longest edge ≤ [maxEdge] and the EXIF orientation baked into the pixels.
     * Also used for the avatar crop (D-017).
     */
    fun decodeUpright(resolver: ContentResolver, uri: Uri, maxEdge: Int): Bitmap {
        // Bounds first, then decode at the smallest power-of-two sample that still covers maxEdge.
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        // decodeStream returns null in bounds mode; only the stream itself may be missing.
        val stream = resolver.openInputStream(uri) ?: throw Failure("unreadable")
        stream.use { BitmapFactory.decodeStream(it, null, bounds) }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw Failure("unreadable")

        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxEdge) sample *= 2
        val decoded = resolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: throw Failure("unreadable")

        val orientation = resolver.openInputStream(uri)?.use {
            runCatching { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) }.getOrNull()
        } ?: ExifInterface.ORIENTATION_NORMAL

        return orient(scaleDown(decoded, maxEdge), orientation)
    }

    private fun scaleDown(bitmap: Bitmap, maxEdge: Int): Bitmap {
        val edge = max(bitmap.width, bitmap.height)
        if (edge <= maxEdge) return bitmap
        val f = maxEdge.toFloat() / edge
        val scaled = Bitmap.createScaledBitmap(bitmap, (bitmap.width * f).roundToInt().coerceAtLeast(1), (bitmap.height * f).roundToInt().coerceAtLeast(1), true)
        if (scaled !== bitmap) bitmap.recycle()
        return scaled
    }

    private fun orient(bitmap: Bitmap, orientation: Int): Bitmap {
        val m = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { m.postRotate(90f); m.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_TRANSVERSE -> { m.postRotate(270f); m.postScale(-1f, 1f) }
            else -> return bitmap
        }
        val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, m, true)
        if (rotated !== bitmap) bitmap.recycle()
        return rotated
    }
}
