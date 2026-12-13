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

    private static let languageKey = "widget.language"

    /// The app's UI language ("vi"/"en"), published for the widget extension: an extension resolves
    /// strings against its own bundle and does not follow the app's per-app language on its own.
    static var sharedLanguage: String? { UserDefaults(suiteName: appGroup)?.string(forKey: languageKey) }

    /// App side: stores the current UI language. True when it changed, so widgets need a reload.
    static func publishLanguage() -> Bool {
        let language = Bundle.main.preferredLocalizations.first ?? "vi"
        guard let defaults = UserDefaults(suiteName: appGroup), defaults.string(forKey: languageKey) != language else {
            return false
        }
        defaults.set(language, forKey: languageKey)
        return true
    }

    static func readSnapshot() -> String? {
        guard let url = snapshotURL else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
