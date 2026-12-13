import Foundation

enum DisplayDate {
    private static let iso: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    // One per language: a widget process can outlive a language change.
    private static let shortVi = shortFormatter(english: false)
    private static let shortEn = shortFormatter(english: true)

    private static func shortFormatter(english: Bool) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: english ? "en_US" : "vi_VN")
        f.timeZone = TimeZone(identifier: "UTC")
        // vi: 01/12/2026 · en: Dec 1, 2026 (a numeric en date would be read month-first).
        f.dateFormat = english ? "MMM d, yyyy" : "dd/MM/yyyy"
        return f
    }

    /// "2026-12-01" → "01/12/2026" (vi) / "Dec 1, 2026" (en); unparseable input is returned unchanged.
    static func short(_ isoDate: String) -> String {
        iso.date(from: isoDate).map { (AppLocale.isEnglish ? shortEn : shortVi).string(from: $0) } ?? isoDate
    }

    /// "2026-12-01" → Date at UTC midnight (for DatePicker round-trips).
    static func date(_ isoDate: String) -> Date? { iso.date(from: isoDate) }

    static func isoString(_ date: Date, in timeZone: TimeZone) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func number(_ n: Int) -> String { n.formatted(.number.locale(AppLocale.current)) }
}
