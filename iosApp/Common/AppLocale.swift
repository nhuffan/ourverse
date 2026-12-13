import Foundation

/// Language the UI is shown in (per-app choice or device language; Vietnamese fallback). Dates and
/// numbers follow it so an English UI never shows Vietnamese formatting and vice versa.
enum AppLocale {
    static var isEnglish: Bool { Bundle.main.preferredLocalizations.first == "en" }
    static var current: Locale { Locale(identifier: isEnglish ? "en_US" : "vi_VN") }
}
