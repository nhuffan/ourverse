import Foundation
import Shared
import WidgetKit

/// Writes the shared widget snapshot into the App Group (atomic replace) and reloads widgets only
/// when the content actually changed (WID-01/02). Decision logic lives in Kotlin `WidgetBridge`.
@MainActor
final class WidgetSync {
    private let bridge = WidgetBridge()
    private let defaults: UserDefaults
    private static let hideNamesKey = "widget.hideNames"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // iOS relaunches the app after a language change, so checking at start is enough.
        if WidgetShared.publishLanguage() { WidgetCenter.shared.reloadAllTimelines() }
    }

    var hideNames: Bool {
        get { defaults.bool(forKey: Self.hideNamesKey) }
        set { defaults.set(newValue, forKey: Self.hideNamesKey) }
    }

    func apply(_ state: AppUiState) {
        guard let url = WidgetShared.snapshotURL else { return }
        let write = bridge.update(state: state, hideNames: hideNames, previousJson: WidgetShared.readSnapshot())
        guard write.changed else { return }
        do {
            if let json = write.json {
                // Readable by the widget once the device has been unlocked after boot.
                try Data(json.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } else if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            // No content in logs: only that the write failed.
            NSLog("WidgetSync: snapshot write failed (%ld)", (error as NSError).code)
        }
        WidgetShared.allKinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) }
    }
}
