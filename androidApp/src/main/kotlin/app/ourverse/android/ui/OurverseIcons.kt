package app.ourverse.android.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

/** Small stroke icon set shared with the design prototype (24dp grid), no icon library needed. */
object OurverseIcons {
    val Home = icon("Home", "M3.5 10.5 12 3.5l8.5 7V20a1 1 0 0 1-1 1H15v-6H9v6H4.5a1 1 0 0 1-1-1z")
    val Book = icon("Book", "M5 4.5A1.5 1.5 0 0 1 6.5 3H20v14.5H6.5A1.5 1.5 0 0 0 5 19zM5 19a1.5 1.5 0 0 0 1.5 1.5H20v-3")
    val Question = icon("Question", "M4 5h16v11H9.5L5 20v-4H4z M10 9.2a2 2 0 1 1 2.6 1.9c-.4.2-.6.5-.6.9v.4 M12 14h.01")
    val Heart = icon("Heart", "M12 20s-7.2-4.4-9-8.6C1.6 8 3.7 4.8 7 4.8c2 0 3.3 1.1 5 3 1.7-1.9 3-3 5-3 3.3 0 5.4 3.2 4 6.6C19.2 15.6 12 20 12 20z")
    val HeartFilled = icon("HeartFilled", "M12 20s-7.2-4.4-9-8.6C1.6 8 3.7 4.8 7 4.8c2 0 3.3 1.1 5 3 1.7-1.9 3-3 5-3 3.3 0 5.4 3.2 4 6.6C19.2 15.6 12 20 12 20z", filled = true)

    val Back = icon("Back", "M15 5 8 12l7 7")
    val More = icon("More", "M12 5.5h.01M12 12h.01M12 18.5h.01")
    val Share = icon("Share", "M12 15V3.5M7.5 8 12 3.5 16.5 8M5 12.5V19a1.5 1.5 0 0 0 1.5 1.5h11A1.5 1.5 0 0 0 19 19v-6.5")
    val Refresh = icon("Refresh", "M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4.5v4.5H15")
    val Sparkle = icon("Sparkle", "M12 4l1.8 4.7L18.5 10.5l-4.7 1.8L12 17l-1.8-4.7L5.5 10.5l4.7-1.8z")
    val People = icon("People", "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3.5 19.5a5.5 5.5 0 0 1 11 0M16 11a2.5 2.5 0 1 0 0-5M17.5 14.5a4.5 4.5 0 0 1 3 5")
    val Clock = icon("Clock", "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17zM12 7.5V12l3 2")
    val Alert = icon("Alert", "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17zM12 8v4.5M12 16h.01")
    val Plus = icon("Plus", "M12 5v14M5 12h14")
    val Pencil = icon("Pencil", "M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4")
    val Trash = icon("Trash", "M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13")
    val Photos = icon("Photos", "M4 5h16v14H4zM4 15.5l4.5-4.5 4 4 3-3 4.5 4.5M15.5 9h.01")
    val Chevron = icon("Chevron", "M9 5l7 7-7 7")
    val Close = icon("Close", "M6.5 6.5l11 11M17.5 6.5l-11 11")
    val Check = icon("Check", "M5 12.5l4.5 4.5L19 7.5")
    val Camera = icon("Camera", "M4 8h3.5L9 5.5h6L16.5 8H20v11H4zM12 16.5a3 3 0 1 0 0-6 3 3 0 0 0 0 6z")

    private fun icon(name: String, path: String, filled: Boolean = false): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).addPath(
            pathData = PathParser().parsePathString(path).toNodes(),
            fill = if (filled) SolidColor(Color.Black) else null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.9f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ).build()
}
