import Foundation

/// Compiled into both the app and the widget extension (no Kotlin types here).
enum WidgetShared {
    static let appGroup = "group.com.ourverse.app"
    static let kind = "LoveCounterWidget"
    static let momentKind = "NextMomentWidget"
    static let allKinds = [kind, momentKind]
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
