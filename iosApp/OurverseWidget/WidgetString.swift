import Foundation

extension String {
    /// Localized in the app's language (`AppLocale`), not the extension's own: `String(localized:)`
    /// alone would follow the extension bundle and ignore the language chosen for Ourverse.
    init(widget key: String.LocalizationValue) {
        var resource = LocalizedStringResource(key)
        resource.locale = AppLocale.current
        self = String(localized: resource)
    }
}
