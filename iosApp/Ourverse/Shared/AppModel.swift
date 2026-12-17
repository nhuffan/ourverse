import Foundation
import Observation
import Shared

/// MainActor adapter: owns the shared `AppController` and mirrors its StateFlow into Swift.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable { case home, diary, questions, us }

    private(set) var state: AppUiState = AppUiState.companion.Initial
    private(set) var diary: DiaryUiState = DiaryUiState.companion.Initial
    private(set) var questions: QuestionUiState = QuestionUiState.companion.Initial
    var selectedTab: Tab = .home
    /// WID-02: device-local preference, applied to the next snapshot write.
    var hideWidgetNames: Bool {
        didSet { widgetSync.hideNames = hideWidgetNames; widgetSync.apply(state) }
    }
    @ObservationIgnored private let widgetSync = WidgetSync()
    /// P1 daily reminder (D-014): device-local preference mirrored here for the settings UI.
    private(set) var reminder: ReminderSettings
    /// The user turned reminders on but iOS notifications are off for Ourverse.
    private(set) var reminderBlocked = false
    @ObservationIgnored private let reminders = ReminderScheduler()
    private(set) var configurationMissing = false
    private let controller: AppController?
    @ObservationIgnored private(set) var diaryController: DiaryController?
    @ObservationIgnored let photoStore = IosDraftPhotoStore()
    @ObservationIgnored private var watcher: Cancellable?
    @ObservationIgnored private var diaryWatcher: Cancellable?
    @ObservationIgnored private(set) var questionController: QuestionController?
    @ObservationIgnored private var questionWatcher: Cancellable?
    @ObservationIgnored private var ourverse: Ourverse?

    init(bundle: Bundle = .main) {
        hideWidgetNames = widgetSync.hideNames
        reminder = reminders.settings
        var url = (bundle.object(forInfoDictionaryKey: "SupabaseURL") as? String) ?? ""
        var key = (bundle.object(forInfoDictionaryKey: "SupabasePublishableKey") as? String) ?? ""
        var secureStore: SecureStore = KeychainStore()
        #if DEBUG
        // UI tests: start signed out against an unreachable placeholder backend (no network needed).
        if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
            url = "https://ui-test.invalid"
            key = "ui-test"
            secureStore = InMemorySecureStore()
        }
        #endif
        guard !url.isEmpty, !key.isEmpty else {
            controller = nil
            configurationMissing = true
            return
        }
        // Content that has a language (frozen question prompts, profile locale) follows the language the
        // UI is actually shown in: the user's per-app choice or device language, Vietnamese fallback.
        let locale = Bundle.main.preferredLocalizations.first ?? "vi"
        let services = Ourverse.companion.create(
            config: SupabaseConfig(url: url, publishableKey: key),
            secureStore: secureStore,
            deviceLocale: locale,
            database: IosLocalKt.iosLocalDatabase(),
            photos: photoStore
        )
        controller = services.app
        diaryController = services.diary
        ourverse = services
        questionController = services.questions
        watcher = controller?.watch { [weak self] newState in
            MainActor.assumeIsolated {
                self?.state = newState
                self?.widgetSync.apply(newState)
                self?.reminders.apply(root: newState.root)
                if newState.root == .signedout { AvatarImageCache.removeAll() }
            }
        }
        diaryWatcher = diaryController?.watch { [weak self] newState in
            MainActor.assumeIsolated {
                self?.diary = newState
            }
        }
        reminders.onOpen = { [weak self] url in self?.open(url) }
        questionWatcher = questionController?.watch { [weak self] newState in
            MainActor.assumeIsolated {
                self?.questions = newState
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
        if url.host == "questions" { selectedTab = .questions }
    }

    // Daily reminder (P1, D-014)
    func setReminderEnabled(_ on: Bool) {
        Task {
            if on {
                let allowed = await reminders.requestPermission()
                reminderBlocked = !allowed
                guard allowed else { return }
            } else {
                reminderBlocked = false
            }
            saveReminder(ReminderSettings(enabled: on, hour: reminder.hour, minute: reminder.minute))
        }
    }

    func setReminderTime(hour: Int, minute: Int) {
        saveReminder(ReminderSettings(enabled: reminder.enabled, hour: Int32(hour), minute: Int32(minute)))
    }

    /// Re-checks permission when Settings may have changed it (app returns to the foreground).
    func refreshReminderPermission() {
        guard reminder.enabled else { reminderBlocked = false; return }
        Task {
            let denied = await reminders.permissionDenied()
            reminderBlocked = denied
        }
    }

    private func saveReminder(_ settings: ReminderSettings) {
        reminders.settings = settings
        reminder = settings
        reminders.apply(root: state.root)
    }

    // Diary (DIA-01/02/03) — forwarded to the shared DiaryController.
    var draftDirectory: URL { URL(fileURLWithPath: photoStore.directory, isDirectory: true) }
    func refreshDiary() { diaryController?.refresh() }
    func loadMoreDiary() { diaryController?.loadMore() }
    func toggleHeart(_ id: String) { diaryController?.toggleHeart(entryId: id) }
    func setDiaryFilter(_ filter: DiaryFilter) { diaryController?.setFilter(filter: filter) }
    func requestMedia(_ paths: [String]) { diaryController?.requestMedia(paths: paths) }
    func newDraft() -> String? { syncDiary(diaryController?.doNewDraft()) }
    func editEntry(_ id: String) -> String? { syncDiary(diaryController?.editEntry(entryId: id)) }

    /// The watcher delivers state asynchronously; a sheet opened right after creating a draft must
    /// already see it, so read the StateFlow's current value synchronously.
    private func syncDiary<T>(_ result: T) -> T {
        if let current = diaryController?.state.value as? DiaryUiState { diary = current }
        return result
    }
    func updateDraft(_ id: String, title: String, content: String, memoryDate: String) {
        diaryController?.updateDraft(id: id, title: title, content: content, memoryDateIso: memoryDate)
    }
    func addPhotos(_ id: String, _ photos: [LocalPhoto]) { diaryController?.addPhotos(id: id, added: photos) }
    func removePhoto(_ id: String, key: String) { diaryController?.removePhoto(id: id, key: key) }
    func discardDraft(_ id: String) { diaryController?.discardDraft(id: id) }
    func publish(_ id: String) { diaryController?.publish(id: id) }
    func resolveConflict(_ id: String, keepMine: Bool) { diaryController?.resolveConflict(id: id, keepMine: keepMine) }
    func deleteEntry(_ id: String) { diaryController?.delete(entryId: id) }
    func dismissDiaryError() { diaryController?.dismissError() }
    // Daily questions (Q-01/02/03) — forwarded to the shared QuestionController.
    func refreshQuestions() { questionController?.refresh() }
    func loadMoreQuestions() { questionController?.loadMore() }
    /// False when rejected locally (empty/too long, already revealed); the error shows in the banner.
    @discardableResult
    func submitAnswer(_ questionId: String, _ body: String) -> Bool {
        questionController?.submit(questionId: questionId, body: body) ?? false
    }
    func dismissQuestionError() { questionController?.dismissError() }
    func disconnect() { controller?.disconnect() }
    func setAvatar(_ jpeg: Data) { controller?.setAvatarData(data: jpeg) }
    func removeAvatar() { controller?.removeAvatar() }
    func loadAvatars() { controller?.loadAvatars() }
    /// SET-01: irreversible; the UI lists the consequences and asks for explicit confirmation first.
    func deleteAccount() { controller?.deleteAccount() }
    /// Spec §8: realtime signals + periodic refresh only while visible.
    func setForeground(_ active: Bool) { ourverse?.setForeground(active: active) }
    func signOut() { controller?.signOut() }
    func refresh() { controller?.refresh() }
    func dismissError() { controller?.dismissError() }
}

#if DEBUG
/// Session store for UI tests: nothing persists, so every launch starts signed out.
private final class InMemorySecureStore: SecureStore {
    private var values: [String: String] = [:]
    func get(key: String) -> String? { values[key] }
    func put(key: String, value: String) { values[key] = value }
    func remove(key: String) { values[key] = nil }
}
#endif
