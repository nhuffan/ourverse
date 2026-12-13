package app.ourverse.android.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.LocalContext
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import app.ourverse.android.R
import app.ourverse.core.widget.WidgetDisplay
import app.ourverse.android.ui.formatNumber
import app.ourverse.android.ui.shortDate

/**
 * "Next moment" countdown (P1.4): days until the sooner of the next day milestone and the next
 * anniversary, from the same shared presenter and snapshot as the counter. Static, dynamic color.
 */
class NextMomentWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Single

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent { GlanceTheme { WidgetContent(context) { MomentContent(it) } } }
    }
}

class NextMomentWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = NextMomentWidget()
}

@Composable
private fun MomentContent(d: WidgetDisplay) {
    val base = openHomeModifier()
    if (d.placeholder) Placeholder(base) else Moment(d, base)
}

@Composable
private fun Moment(d: WidgetDisplay, modifier: GlanceModifier) {
    val context = LocalContext.current
    val locale = widgetLocale()
    val ink = GlanceTheme.colors.onTertiaryContainer
    val celebration = when {
        d.celebratingYears > 0 -> context.resources.getQuantityString(R.plurals.celebrate_short_years, d.celebratingYears, d.celebratingYears)
        d.celebratingDays > 0 -> context.getString(R.string.celebrate_short_days, formatNumber(d.celebratingDays, locale))
        else -> null
    }
    val title = if (d.nextMomentIsAnniversary) {
        context.getString(R.string.next_anniversary_title, d.nextMomentValue)
    } else {
        context.getString(R.string.milestone_title, formatNumber(d.nextMomentValue, locale))
    }
    Column(
        modifier.background(GlanceTheme.colors.tertiaryContainer).padding(14.dp)
            .semantics {
                contentDescription = celebration
                    ?: "$title, ${context.resources.getQuantityString(R.plurals.days_left, d.daysUntilNextMoment, d.daysUntilNextMoment)}"
            },
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Heart(ink)
            Text(
                context.getString(if (celebration == null) R.string.moment_widget_name else R.string.widget_today),
                maxLines = 1,
                style = TextStyle(color = ink, fontSize = 12.sp, fontWeight = FontWeight.Medium),
                modifier = GlanceModifier.padding(start = 4.dp),
            )
        }
        Spacer(GlanceModifier.defaultWeight())
        if (celebration != null) {
            Text(celebration, maxLines = 2, style = TextStyle(color = ink, fontSize = 20.sp, fontWeight = FontWeight.Bold))
            Text(context.getString(R.string.moment_congrats), maxLines = 1, style = TextStyle(color = ink, fontSize = 12.sp))
        } else {
            Text(title, maxLines = 1, style = TextStyle(color = ink, fontSize = 14.sp, fontWeight = FontWeight.Bold))
            Row(verticalAlignment = Alignment.Bottom) {
                Text(formatNumber(d.daysUntilNextMoment, locale), maxLines = 1, style = TextStyle(color = ink, fontSize = 34.sp, fontWeight = FontWeight.Bold))
                Text(
                    context.getString(R.string.moment_to_go),
                    maxLines = 1,
                    style = TextStyle(color = ink, fontSize = 12.sp, fontWeight = FontWeight.Medium),
                    modifier = GlanceModifier.padding(start = 4.dp, bottom = 6.dp),
                )
            }
            LinearProgressIndicator(
                progress = d.progressToNextMoment.toFloat().coerceIn(0f, 1f),
                modifier = GlanceModifier.fillMaxWidth().height(5.dp),
                color = GlanceTheme.colors.tertiary,
                backgroundColor = GlanceTheme.colors.surfaceVariant,
            )
            Spacer(GlanceModifier.height(4.dp))
            Text(shortDate(d.nextMomentIso, locale), maxLines = 1, style = TextStyle(color = ink, fontSize = 11.sp))
        }
    }
}
