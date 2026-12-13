package app.ourverse.android.widget

import android.content.Context
import android.content.Intent
import androidx.core.net.toUri
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import app.ourverse.android.MainActivity
import app.ourverse.android.R
import app.ourverse.core.widget.WidgetDisplay
import app.ourverse.core.widget.WidgetPresenter

/**
 * Glance love counter (WID-01/02). Reads the app-private snapshot and evaluates the shared Kotlin
 * calculator "now" — so it keeps counting offline. Static (no animation), dynamic color via GlanceTheme.
 */
class LoveCounterWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(SLIM, WIDE_SLIM, SMALL, MEDIUM))

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val display = WidgetPresenter().displayAt(WidgetSnapshotStore(context).read(), System.currentTimeMillis())
        provideContent { GlanceTheme { CounterContent(display) } }
    }

    companion object {
        /** One row (P1.4). Responsive mode reports the bucket, not the real size, so wide gets its own. */
        val SLIM = DpSize(180.dp, 48.dp)
        val WIDE_SLIM = DpSize(320.dp, 48.dp)
        val SMALL = DpSize(110.dp, 110.dp)
        val MEDIUM = DpSize(250.dp, 110.dp)
    }
}

class LoveCounterWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = LoveCounterWidget()
}

/** Opens the Home tab; shared by every Ourverse widget. */
@Composable
internal fun openHomeModifier(): GlanceModifier {
    val context = LocalContext.current
    val open = actionStartActivity(
        Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .setData(MainActivity.HOME_URI.toUri())
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
    )
    return GlanceModifier.fillMaxSize().cornerRadius(24.dp).clickable(open)
}

@Composable
private fun CounterContent(d: WidgetDisplay) {
    val base = openHomeModifier()
    val size = LocalSize.current
    when {
        d.placeholder && size.height < LoveCounterWidget.SMALL.height -> SlimPlaceholder(base)
        d.placeholder -> Placeholder(base)
        size.height < LoveCounterWidget.SMALL.height -> Slim(d, base)
        size.width >= LoveCounterWidget.MEDIUM.width -> Medium(d, base)
        else -> Small(d, base)
    }
}

/** One-row style: heart, day count, and the next anniversary when there is room. */
@Composable
private fun Slim(d: WidgetDisplay, modifier: GlanceModifier) {
    val context = LocalContext.current
    val ink = GlanceTheme.colors.onPrimaryContainer
    val trailing = when {
        d.celebratingYears > 0 -> context.resources.getQuantityString(R.plurals.celebrate_short_years, d.celebratingYears, d.celebratingYears)
        d.celebratingDays > 0 -> context.getString(R.string.celebrate_short_days, formatNumber(d.celebratingDays))
        else -> context.getString(R.string.next_anniversary_title, d.nextAnniversaryYears) + " · " +
            context.resources.getQuantityString(R.plurals.days_left, d.daysUntilNextAnniversary, d.daysUntilNextAnniversary)
    }
    Row(
        modifier.background(GlanceTheme.colors.primaryContainer).padding(horizontal = 14.dp)
            .semantics { contentDescription = "${d.daysTogether} ${context.getString(R.string.days_together)}" },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Heart(ink)
        Text(
            formatNumber(d.daysTogether),
            maxLines = 1,
            style = TextStyle(color = ink, fontSize = 20.sp, fontWeight = FontWeight.Bold),
            modifier = GlanceModifier.padding(start = 6.dp),
        )
        Text(
            context.getString(R.string.days_together),
            maxLines = 1,
            style = TextStyle(color = ink, fontSize = 12.sp, fontWeight = FontWeight.Medium),
            modifier = GlanceModifier.padding(start = 4.dp),
        )
        if (LocalSize.current.width >= LoveCounterWidget.WIDE_SLIM.width) {
            Text(
                trailing,
                maxLines = 1,
                style = TextStyle(color = ink, fontSize = 12.sp, textAlign = androidx.glance.text.TextAlign.End),
                modifier = GlanceModifier.defaultWeight().padding(start = 8.dp),
            )
        }
    }
}

@Composable
private fun SlimPlaceholder(modifier: GlanceModifier) {
    val context = LocalContext.current
    val sub = GlanceTheme.colors.onSurfaceVariant
    Row(
        modifier.background(GlanceTheme.colors.widgetBackground).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Heart(sub)
        Text(
            context.getString(R.string.app_name),
            maxLines = 1,
            style = TextStyle(color = sub, fontSize = 12.sp, fontWeight = FontWeight.Medium),
            modifier = GlanceModifier.padding(start = 6.dp),
        )
    }
}

@Composable
private fun Small(d: WidgetDisplay, modifier: GlanceModifier) {
    val context = LocalContext.current
    val ink = GlanceTheme.colors.onPrimaryContainer
    val caption = when {
        d.celebratingYears > 0 -> context.resources.getQuantityString(R.plurals.celebrate_short_years, d.celebratingYears, d.celebratingYears)
        d.celebratingDays > 0 -> context.getString(R.string.celebrate_short_days, formatNumber(d.celebratingDays))
        else -> context.getString(R.string.days_together)
    }
    Column(
        modifier.background(GlanceTheme.colors.primaryContainer).padding(14.dp)
            .semantics { contentDescription = "${d.daysTogether} ${context.getString(R.string.days_together)}" },
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Heart(ink)
            Text(
                d.names.ifEmpty { context.getString(R.string.app_name) },
                maxLines = 1,
                style = TextStyle(color = ink, fontSize = 12.sp, fontWeight = FontWeight.Medium),
                modifier = GlanceModifier.padding(start = 4.dp),
            )
        }
        Spacer(GlanceModifier.defaultWeight())
        Text(formatNumber(d.daysTogether), maxLines = 1, style = TextStyle(color = ink, fontSize = 40.sp, fontWeight = FontWeight.Bold))
        Text(caption, maxLines = 1, style = TextStyle(color = ink, fontSize = 12.sp, fontWeight = FontWeight.Medium))
    }
}

@Composable
private fun Medium(d: WidgetDisplay, modifier: GlanceModifier) {
    val context = LocalContext.current
    val ink = GlanceTheme.colors.onSurface
    val sub = GlanceTheme.colors.onSurfaceVariant
    Row(modifier.background(GlanceTheme.colors.widgetBackground).padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(
            GlanceModifier.size(96.dp).cornerRadius(28.dp).background(GlanceTheme.colors.primary),
            contentAlignment = Alignment.Center,
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(formatNumber(d.daysTogether), maxLines = 1, style = TextStyle(color = GlanceTheme.colors.onPrimary, fontSize = 28.sp, fontWeight = FontWeight.Bold))
                Text(context.getString(R.string.widget_days), style = TextStyle(color = GlanceTheme.colors.onPrimary, fontSize = 11.sp))
            }
        }
        Column(GlanceModifier.defaultWeight().fillMaxHeight().padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            val celebrating = d.celebratingYears > 0
            Text(
                context.getString(if (celebrating) R.string.widget_today else R.string.widget_next),
                maxLines = 1,
                style = TextStyle(color = sub, fontSize = 12.sp, fontWeight = FontWeight.Medium),
            )
            Text(
                context.getString(R.string.next_anniversary_title, if (celebrating) d.celebratingYears else d.nextAnniversaryYears),
                style = TextStyle(color = ink, fontSize = 16.sp, fontWeight = FontWeight.Bold),
            )
            Text(
                if (celebrating) context.getString(R.string.widget_congrats)
                else context.resources.getQuantityString(R.plurals.widget_until, d.daysUntilNextAnniversary, shortDate(d.nextAnniversaryIso), d.daysUntilNextAnniversary),
                maxLines = 1,
                style = TextStyle(color = sub, fontSize = 12.sp),
            )
            Spacer(GlanceModifier.height(8.dp))
            LinearProgressIndicator(
                progress = d.progressToNextAnniversary.toFloat().coerceIn(0f, 1f),
                modifier = GlanceModifier.fillMaxWidth().height(5.dp),
                color = GlanceTheme.colors.primary,
                backgroundColor = GlanceTheme.colors.secondaryContainer,
            )
        }
    }
}

@Composable
internal fun Placeholder(modifier: GlanceModifier) {
    val context = LocalContext.current
    val sub = GlanceTheme.colors.onSurfaceVariant
    Column(
        modifier.background(GlanceTheme.colors.widgetBackground).padding(12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Heart(sub)
        Text(context.getString(R.string.app_name), style = TextStyle(color = sub, fontSize = 12.sp, fontWeight = FontWeight.Medium))
        Text(
            context.getString(R.string.widget_placeholder_body),
            style = TextStyle(color = sub, fontSize = 11.sp, textAlign = androidx.glance.text.TextAlign.Center),
        )
    }
}

@Composable
internal fun Heart(tint: ColorProvider) {
    Image(
        provider = ImageProvider(R.drawable.ic_widget_heart),
        contentDescription = null,
        colorFilter = ColorFilter.tint(tint),
        modifier = GlanceModifier.size(14.dp),
    )
}

/** 1248 → "1.248" (vi grouping, same as the app). */
internal fun formatNumber(n: Int): String = n.toString().reversed().chunked(3).joinToString(".").reversed()

/** "2026-12-01" → "01/12/2026". */
internal fun shortDate(iso: String): String = iso.split("-").takeIf { it.size == 3 }?.reversed()?.joinToString("/") ?: iso
