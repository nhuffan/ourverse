import Foundation
import Observation
import Shared

/// MainActor adapter: owns the shared `AppController` and mirrors its StateFlow into Swift.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable { case home, diary, questions, us }

    private(set) var state: AppUiState = AppUiState.companion.Initial
    var selectedTab: Tab = .home
    /// WID-02: device-local preference, applied to the next snapshot write.
    var hideWidgetNames: Bool {
        didSet { widgetSync.hideNames = hideWidgetNames; widgetSync.apply(state) }
    }
    @ObservationIgnored private let widgetSync = WidgetSync()
    private(set) var configurationMissing = false
    private let controller: AppController?
    @ObservationIgnored private var watcher: Cancellable?

    init(bundle: Bundle = .main) {
        hideWidgetNames = widgetSync.hideNames
        let url = (bundle.object(forInfoDictionaryKey: "SupabaseURL") as? String) ?? ""
        let key = (bundle.object(forInfoDictionaryKey: "SupabasePublishableKey") as? String) ?? ""
        guard !url.isEmpty, !key.isEmpty else {
            controller = nil
            configurationMissing = true
            return
        }
        let locale = Locale.preferredLanguages.first ?? "vi"
        controller = AppController.companion.create(
            config: SupabaseConfig(url: url, publishableKey: key),
            secureStore: KeychainStore(),
            deviceLocale: locale
        )
        watcher = controller?.watch { [weak self] newState in
            MainActor.assumeIsolated {
                self?.state = newState
                self?.widgetSync.apply(newState)
            }
        }
    }

    // Intents — forwarded 1:1 to the shared controller.
    func signIn(email: String, password: String) { controller?.signIn(email: email, password: password) }
    func signUp(email: String, password: String) { controller?.signUp(email: email, password: password) }
    func saveProfile(_ name: String) { controller?.saveProfile(displayName: name) }
    func createSpace() { controller?.createSpace() }
    func joinSpace(_ code: String) { controller?.joinSpace(code: code) }
    func rotateInvite() { controller?.rotateInvite() }
    func saveRelationship(startedOn: String, timeZone: String) {
        controller?.saveRelationship(startedOnIso: startedOn, timeZoneId: timeZone)
    }
    /// Widget tap / deep link (WID-01). Unknown routes are ignored.
    func open(_ url: URL) {
        guard url.scheme == "ourverse" else { return }
        if url.host == "home" { selectedTab = .home }
    }
    func disconnect() { controller?.disconnect() }
    func signOut() { controller?.signOut() }
    func refresh() { controller?.refresh() }
    func dismissError() { controller?.dismissError() }
}
