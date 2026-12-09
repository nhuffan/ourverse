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

    private fun icon(name: String, path: String): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).addPath(
            pathData = PathParser().parsePathString(path).toNodes(),
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.9f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ).build()
}
