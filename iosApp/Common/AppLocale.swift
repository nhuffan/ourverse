import Foundation

/// Language the UI is shown in (per-app choice or device language; Vietnamese fallback). Dates and
/// numbers follow it so an English UI never shows Vietnamese formatting and vice versa.
enum AppLocale {
    static var languageCode: String {
        // The widget extension follows the language the app published, not its own bundle's.
        if Bundle.main.bundleURL.pathExtension == "appex", let shared = WidgetShared.sharedLanguage { return shared }
        return Bundle.main.preferredLocalizations.first ?? "vi"
    }
    static var isEnglish: Bool { languageCode == "en" }
    static var current: Locale { Locale(identifier: isEnglish ? "en_US" : "vi_VN") }
}
