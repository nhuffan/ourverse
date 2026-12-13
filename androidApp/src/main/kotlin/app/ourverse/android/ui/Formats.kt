package app.ourverse.android.ui

import java.text.NumberFormat
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Grouped with the language's separator: 1.234 (vi) / 1,234 (en). */
internal fun formatNumber(n: Int, locale: Locale = Locale.getDefault()): String =
    NumberFormat.getIntegerInstance(locale).format(n)

/** "2026-12-01" → "01/12/2026" (vi) or "Dec 1, 2026" (en, a numeric date would read month-first). */
internal fun shortDate(iso: String, locale: Locale = Locale.getDefault()): String {
    val date = runCatching { LocalDate.parse(iso) }.getOrNull() ?: return iso
    val pattern = if (locale.language == "en") "MMM d, yyyy" else "dd/MM/yyyy"
    return date.format(DateTimeFormatter.ofPattern(pattern, locale))
}
