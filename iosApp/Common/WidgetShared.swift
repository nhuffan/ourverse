import Foundation

/// Compiled into both the app and the widget extension (no Kotlin types here).
enum WidgetShared {
    static let appGroup = "group.com.ourverse.app"
    static let kind = "LoveCounterWidget"
    static let homeURL = URL(string: "ourverse://home")!

    /// `group.com.ourverse.app/widget-snapshot.json` — the only data the widget can see (spec §9).
    static var snapshotURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget-snapshot.json")
    }

    static func readSnapshot() -> String? {
        guard let url = snapshotURL else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

enum DisplayDate {
    private static let iso: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let short: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "vi_VN")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    /// "2026-12-01" → "01/12/2026"; unparseable input is returned unchanged.
    static func short(_ isoDate: String) -> String {
        iso.date(from: isoDate).map { short.string(from: $0) } ?? isoDate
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

    static func number(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "vi_VN"))) }
}
