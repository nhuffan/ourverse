package app.ourverse.android.ui

import android.graphics.Bitmap
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.ourverse.android.R
import coil3.compose.SubcomposeAsyncImage
import coil3.request.CachePolicy
import coil3.request.ImageRequest
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Profile photo in a circle (AUTH-02, D-017). Shows the initial on a gradient while there is no photo,
 * while it loads, or when it cannot be read (e.g. offline). Mirrors iOS `AvatarCircle`.
 */
@Composable
fun ProfileAvatar(
    name: String?,
    path: String?,
    urls: Map<String, String>,
    colors: List<Color>,
    sizeDp: Int,
    modifier: Modifier = Modifier,
    onNeedUrl: () -> Unit = {},
) {
    val url = path?.let { urls[it] }
    LaunchedEffect(path) { if (path != null) onNeedUrl() }
    val initial: @Composable () -> Unit = {
        Box(Modifier.fillMaxSize().background(Brush.linearGradient(colors)), contentAlignment = Alignment.Center) {
            Text(name?.take(1)?.uppercase().orEmpty(), color = Color.White, fontWeight = FontWeight.Bold, fontSize = (sizeDp * 0.4f).sp)
        }
    }
    Box(modifier.size(sizeDp.dp).clip(CircleShape), contentAlignment = Alignment.Center) {
        if (path == null || url == null) {
            initial()
        } else {
            val context = LocalContext.current
            val request = remember(url, path) {
                ImageRequest.Builder(context)
                    .data(url)
                    // Keyed by Storage path: a renewed signed URL reuses the decoded image, nothing goes to disk.
                    .memoryCacheKey(path)
                    .placeholderMemoryCacheKey(path)
                    .diskCachePolicy(CachePolicy.DISABLED)
                    .build()
            }
            SubcomposeAsyncImage(
                model = request,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                loading = { initial() },
                error = { initial() },
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

/** Square JPEG side for avatars; the server accepts up to 1 MB. */
private const val AVATAR_PX = 512

/**
 * Full-screen crop: drag and pinch the photo inside a circle, then export a 512 × 512 JPEG.
 * `Bitmap.compress` writes no metadata, so no EXIF / GPS leaves the device.
 */
@Composable
fun AvatarCropDialog(source: Bitmap, onDismiss: () -> Unit, onDone: (ByteArray) -> Unit) {
    val image: ImageBitmap = remember(source) { source.asImageBitmap() }
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var sidePx by remember { mutableFloatStateOf(1f) }

    fun displaySize(side: Float, s: Float): Size {
        val fill = side / max(min(source.width, source.height), 1)
        return Size(source.width * fill * s, source.height * fill * s)
    }

    fun clamp(o: Offset, side: Float, s: Float): Offset {
        val d = displaySize(side, s)
        val mx = max((d.width - side) / 2, 0f)
        val my = max((d.height - side) / 2, 0f)
        return Offset(o.x.coerceIn(-mx, mx), o.y.coerceIn(-my, my))
    }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().background(Color.Black).systemBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel), color = Color.White) }
                Text(stringResource(R.string.avatar_title), color = Color.White, style = MaterialTheme.typography.titleMedium)
                TextButton(onClick = {
                    renderAvatar(source, sidePx, scale, offset)?.let(onDone)
                }) { Text(stringResource(R.string.avatar_use), color = MaterialTheme.colorScheme.inversePrimary) }
            }
            BoxWithConstraints(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                val density = LocalDensity.current
                val side = with(density) { (minOf(maxWidth, maxHeight) - 32.dp).toPx() }
                SideEffect { sidePx = side }
                val hint = stringResource(R.string.avatar_crop_hint)
                Canvas(
                    Modifier
                        .size(with(density) { side.toDp() })
                        .semantics { contentDescription = hint }
                        .pointerInput(source, side) {
                            detectTransformGestures { _, pan, zoom, _ ->
                                scale = (scale * zoom).coerceIn(1f, 5f)
                                offset = clamp(offset + pan, side, scale)
                            }
                        },
                ) {
                    val d = displaySize(side, scale)
                    val left = (side - d.width) / 2 + offset.x
                    val top = (side - d.height) / 2 + offset.y
                    clipRect(0f, 0f, side, side) {
                        drawImage(
                            image,
                            dstOffset = IntOffset(left.roundToInt(), top.roundToInt()),
                            dstSize = IntSize(d.width.roundToInt(), d.height.roundToInt()),
                        )
                    }
                    // Dim the corners outside the circle.
                    val dim = Path().apply {
                        fillType = PathFillType.EvenOdd
                        addRect(Rect(0f, 0f, side, side))
                        addOval(Rect(0f, 0f, side, side))
                    }
                    drawPath(dim, Color.Black.copy(alpha = 0.55f))
                    drawCircle(Color.White.copy(alpha = 0.9f), radius = side / 2, style = Stroke(width = 1.dp.toPx()))
                }
            }
        }
    }
}

private fun renderAvatar(source: Bitmap, side: Float, scale: Float, offset: Offset): ByteArray? {
    if (side <= 1f) return null
    val k = AVATAR_PX / side
    val fill = side / max(min(source.width, source.height), 1)
    val w = source.width * fill * scale
    val h = source.height * fill * scale
    val out = Bitmap.createBitmap(AVATAR_PX, AVATAR_PX, Bitmap.Config.ARGB_8888)
    val canvas = AndroidCanvas(out)
    canvas.drawColor(android.graphics.Color.BLACK)
    val left = ((side - w) / 2 + offset.x) * k
    val top = ((side - h) / 2 + offset.y) * k
    canvas.drawBitmap(source, null, RectF(left, top, left + w * k, top + h * k), Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG))
    return try {
        intArrayOf(85, 75, 60).asSequence().map { quality ->
            ByteArrayOutputStream().use { stream ->
                out.compress(Bitmap.CompressFormat.JPEG, quality, stream)
                stream.toByteArray()
            }
        }.firstOrNull { it.size <= 1_000_000 }
    } finally {
        out.recycle()
    }
}
