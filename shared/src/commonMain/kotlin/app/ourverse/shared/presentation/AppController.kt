package app.ourverse.shared.presentation

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.data.local.BootstrapCache
import app.ourverse.shared.data.remote.SupabaseAccountRepository
import app.ourverse.shared.data.remote.SupabaseConfig
import app.ourverse.shared.data.remote.createOurverseSupabase
import app.ourverse.shared.domain.love.LoveCalendar
import app.ourverse.shared.domain.love.StartDateValidation
import app.ourverse.shared.domain.model.Bootstrap
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.domain.model.InviteRules
import app.ourverse.shared.domain.model.PartnerProfile
import app.ourverse.shared.domain.model.Profile
import app.ourverse.shared.domain.model.ProfileRules
import app.ourverse.shared.domain.model.SetupState
import app.ourverse.shared.domain.repository.AccountRepository
import app.ourverse.shared.domain.repository.AuthStatus
import app.ourverse.shared.platform.SecureStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlin.time.Clock
import kotlin.time.Duration.Companion.minutes
import kotlin.uuid.Uuid

/** Root states from spec §3. */
enum class RootState { Loading, SignedOut, NeedsProfile, Unpaired, WaitingPartner, NeedsRelationshipSetup, Ready }

data class AppUiState(
    val root: RootState = RootState.Loading,
    val busy: Boolean = false,
    val error: AppError? = null,
    val profile: Profile? = null,
    val partner: PartnerProfile? = null,
    val couple: Couple? = null,
    /** Plaintext code is only known right after create/rotate; the server keeps a digest. */
    val inviteCode: String? = null,
    val inviteExpiresAtIso: String? = null,
    /** Last refresh failed for a transient reason; UI shows cached/stale + retry. */
    val stale: Boolean = false,
    /** Signed URLs for the profile and partner avatars, keyed by avatar path; missing → show initials. */
    val avatarUrls: Map<String, String> = emptyMap(),
) {
    companion object {
        /** Swift has no access to Kotlin default arguments. */
        val Initial = AppUiState()
    }
}

fun interface Cancellable { fun cancel() }

/**
 * Shared onboarding/session state machine used by both apps. UI calls the intent methods and
 * renders [state]; nothing here is platform specific.
 */
class AppController(
    private val repository: AccountRepository,
    private val scope: CoroutineScope,
    private val clock: Clock = Clock.System,
    private val deviceLocale: () -> String = { "vi" },
    private val bootstrapCache: BootstrapCache? = null,
) {
    private val _state = MutableStateFlow(AppUiState())
    val state: StateFlow<AppUiState> = _state.asStateFlow()

    /** Operation ids per intent, reused across retries until the server answers definitively (spec §6, §8). */
    private val pendingOperations = mutableMapOf<String, String>()

    init {
        scope.launch {
            repository.authStatus.collect { status ->
                when (status) {
                    AuthStatus.Initializing -> _state.update { it.copy(root = RootState.Loading) }
                    AuthStatus.SignedIn -> refresh()
                    AuthStatus.SignedOut -> {
                        pendingOperations.clear()
                        // Keep a sign-in error visible (e.g. wrong password) across the SignedOut emission.
                        _state.update { AppUiState(root = RootState.SignedOut, busy = it.busy, error = it.error) }
                    }
                }
            }
        }
    }

    /** Swift bridge: observe state on the main thread; cancel when the view model goes away. */
    fun watch(onChange: (AppUiState) -> Unit): Cancellable {
        val job = scope.launch { state.collect { onChange(it) } }
        return Cancellable { job.cancel() }
    }

    fun dismissError() = _state.update { it.copy(error = null) }

    // ---- auth (AUTH-01, email + password per D-007)

    fun signIn(email: String, password: String) = authenticate(email, password) { e, p -> repository.signIn(e, p) }

    fun signUp(email: String, password: String) = authenticate(email, password) { e, p -> repository.signUp(e, p) }

    private fun authenticate(email: String, password: String, block: suspend (String, String) -> Unit) {
        val trimmed = email.trim()
        if (!EMAIL.matches(trimmed)) return fail(AppError(ErrorCode.INVALID_INPUT, "EMAIL_INVALID"))
        if (password.length < MIN_PASSWORD) return fail(AppError(ErrorCode.INVALID_INPUT, "PASSWORD_SHORT"))
        run {
            block(trimmed, password)
            // The SDK publishes SignedIn *before* the call returns, so the collector's refresh() is
            // dropped by the busy guard. Load bootstrap here instead of relying on that emission.
            apply(repository.bootstrap())
        }
    }

    fun signOut() = run {
        repository.signOut()
        // Local private content is purged by the SignedOut transition (no caches exist yet in Stage 2).
        _state.value = AppUiState(root = RootState.SignedOut)
    }

    // ---- bootstrap

    fun refresh() {
        // A refresh requested while another call is in flight (realtime signal, timer) runs afterwards
        // instead of being dropped, so the newest server state is never missed.
        if (_state.value.busy) {
            refreshRequested = true
            return
        }
        run(
            markStaleOnNetworkError = true,
            onError = { if (it.code == ErrorCode.NETWORK) applyCachedBootstrap() },
        ) { apply(repository.bootstrap()) }
    }

    private var refreshRequested = false

    /** Cold start without network: open the last known state (marked stale) instead of a blank screen. */
    private fun applyCachedBootstrap() {
        if (_state.value.root != RootState.Loading) return
        val userId = repository.currentUserId() ?: return
        val cached = bootstrapCache?.loadBootstrap(userId) ?: return
        if (cached.profile?.id != userId) return
        apply(cached, persist = false)
    }

    // ---- profile (AUTH-02)

    fun saveProfile(displayName: String) {
        if (!ProfileRules.isValidName(displayName)) {
            return fail(AppError(ErrorCode.INVALID_INPUT, "DISPLAY_NAME_LENGTH"))
        }
        val name = ProfileRules.normalizeName(displayName)
        val locale = if (deviceLocale().startsWith("en")) "en" else "vi"
        mutate("profile:$name:$locale") { op ->
            repository.upsertProfile(name, locale, op)
            apply(repository.bootstrap())
        }
    }

    // ---- private avatar (AUTH-02, D-017)

    /** [jpeg] is the cropped square photo (≤ 1 MB, no metadata) produced by the platform picker. */
    fun setAvatar(jpeg: ByteArray) {
        if (jpeg.isEmpty() || jpeg.size > MAX_AVATAR_BYTES) return fail(AppError(ErrorCode.INVALID_INPUT, "AVATAR_TYPE"))
        // Keyed by content: a retry of the same photo reuses its slot, a different photo gets a new one.
        val intent = "avatar:${jpeg.size}:${jpeg.contentHashCode()}"
        val setKey = "$intent:set"
        mutate(intent) { op ->
            val setOp = pendingOperations.getOrPut(setKey) { Uuid.random().toString() }
            try {
                val path = repository.prepareAvatar(op)
                repository.uploadAvatar(path, jpeg)
                repository.setAvatar(path, setOp)
            } catch (e: OurverseException) {
                if (!e.error.code.isRetriable) pendingOperations.remove(setKey)
                throw e
            }
            pendingOperations.remove(setKey)
            apply(repository.bootstrap())
        }
    }

    fun removeAvatar() = mutate("remove_avatar") { op ->
        repository.removeAvatar(op)
        apply(repository.bootstrap())
    }

    /**
     * Fetches signed URLs for avatars that have none or whose URL is about to run out. Runs after every
     * bootstrap; screens also call it when they appear, since URLs only last a few minutes.
     */
    fun loadAvatars() {
        val paths = avatarPaths(_state.value)
        val now = clock.now()
        val due = paths.filter { path ->
            val fetched = avatarFetchedAt[path]
            path !in _state.value.avatarUrls || fetched == null || now - fetched >= AVATAR_URL_RENEW
        }
        if (due.isEmpty() || avatarsLoading) return
        avatarsLoading = true
        scope.launch {
            try {
                val urls = repository.avatarUrls(due)
                val fetchedAt = clock.now()
                urls.keys.forEach { avatarFetchedAt[it] = fetchedAt }
                _state.update { s ->
                    val live = avatarPaths(s)
                    s.copy(avatarUrls = (s.avatarUrls + urls).filterKeys { it in live })
                }
            } catch (_: OurverseException) {
                // Initials stay; the next bootstrap or screen visit tries again.
            } finally {
                avatarsLoading = false
            }
        }
    }

    private val avatarFetchedAt = mutableMapOf<String, kotlin.time.Instant>()
    private var avatarsLoading = false

    private fun avatarPaths(s: AppUiState): Set<String> = setOfNotNull(s.profile?.avatarPath, s.partner?.avatarPath)

    // ---- pairing (PAIR-01/02)

    fun createSpace() = mutate("create_couple") { op ->
        val invite = repository.createCouple(op)
        apply(repository.bootstrap())
        _state.update { it.copy(inviteCode = invite.code, inviteExpiresAtIso = invite.expiresAtIso) }
    }

    fun rotateInvite() {
        val coupleId = _state.value.couple?.id ?: return
        mutate("rotate:$coupleId") { op ->
            val invite = repository.rotateInvite(coupleId, op)
            _state.update { it.copy(inviteCode = invite.code, inviteExpiresAtIso = invite.expiresAtIso) }
        }
    }

    fun joinSpace(code: String) {
        if (!InviteRules.isWellFormed(code)) return fail(AppError(ErrorCode.INVITE_INVALID))
        val normalized = InviteRules.normalize(code)
        mutate("join:$normalized") { op ->
            repository.joinCouple(normalized, op)
            apply(repository.bootstrap())
        }
    }

    fun disconnect() {
        val coupleId = _state.value.couple?.id ?: return
        mutate("disconnect:$coupleId") { op ->
            repository.disconnect(coupleId, op)
            _state.update { it.copy(inviteCode = null, inviteExpiresAtIso = null) }
            apply(repository.bootstrap())
        }
    }

    /**
     * SET-01 account deletion. The server archives the space (the partner loses access too), deletes own
     * diary entries, photos (queued), answers, profile and identity; locally everything is purged by the
     * SignedOut transition.
     */
    fun deleteAccount() = mutate("delete_account") { _ ->
        repository.deleteAccount()
        pendingOperations.clear()
        _state.value = AppUiState(root = RootState.SignedOut)
    }

    // ---- relationship setup (LOVE-01)

    fun saveRelationship(startedOnIso: String, timeZoneId: String) {
        val couple = _state.value.couple ?: return
        val date = runCatching { LocalDate.parse(startedOnIso) }.getOrNull()
            ?: return fail(AppError(ErrorCode.INVALID_INPUT, "DATE"))
        val tz = runCatching { TimeZone.of(timeZoneId) }.getOrNull()
            ?: return fail(AppError(ErrorCode.INVALID_INPUT, "TIMEZONE"))
        val today = LoveCalendar(clock).today(tz)
        if (LoveCalendar.validateStartDate(date, today) == StartDateValidation.FutureDate) {
            return fail(AppError(ErrorCode.INVALID_INPUT, "FUTURE_DATE"))
        }
        mutate("relationship:${couple.id}:$date:$timeZoneId:${couple.version}") { op ->
            repository.updateRelationship(couple.id, date.toString(), timeZoneId, couple.version, op)
            apply(repository.bootstrap())
        }
    }

    // ---- internals

    private fun apply(bootstrap: Bootstrap, persist: Boolean = true) {
        if (persist) {
            repository.currentUserId()?.let { userId ->
                bootstrapCache?.saveBootstrap(userId, bootstrap)
                bootstrapCache?.purgeBootstrapExcept(userId)
            }
        }
        applyState(bootstrap)
    }

    private fun applyState(bootstrap: Bootstrap) {
        applyBootstrapState(bootstrap)
        loadAvatars()
    }

    private fun applyBootstrapState(bootstrap: Bootstrap) = _state.update { current ->
        val sameCouple = current.couple?.id == bootstrap.couple?.id
        val live = setOfNotNull(bootstrap.profile?.avatarPath, bootstrap.partner?.avatarPath)
        current.copy(
            avatarUrls = current.avatarUrls.filterKeys { it in live },
            root = bootstrap.state.toRoot(),
            profile = bootstrap.profile,
            partner = bootstrap.partner,
            couple = bootstrap.couple,
            inviteCode = if (sameCouple && bootstrap.state == SetupState.WaitingPartner) current.inviteCode else null,
            inviteExpiresAtIso = bootstrap.inviteExpiresAtIso,
            stale = false,
        )
    }

    private fun mutate(intent: String, block: suspend (operationId: String) -> Unit) {
        val operationId = pendingOperations.getOrPut(intent) { Uuid.random().toString() }
        run(onError = { error -> if (!error.code.isRetriable) pendingOperations.remove(intent) }) {
            block(operationId)
            pendingOperations.remove(intent)
        }
    }

    private fun run(
        markStaleOnNetworkError: Boolean = false,
        onError: (AppError) -> Unit = {},
        block: suspend () -> Unit,
    ) {
        if (_state.value.busy) return
        _state.update { it.copy(busy = true, error = null) }
        scope.launch {
            try {
                block()
            } catch (e: OurverseException) {
                onError(e.error)
                if (e.error.code == ErrorCode.UNAUTHENTICATED) {
                    _state.value = AppUiState(root = RootState.SignedOut)
                } else {
                    _state.update {
                        it.copy(error = e.error, stale = it.stale || (markStaleOnNetworkError && e.error.code == ErrorCode.NETWORK))
                    }
                }
            } finally {
                _state.update { it.copy(busy = false) }
                if (refreshRequested) {
                    refreshRequested = false
                    if (_state.value.root != RootState.SignedOut && _state.value.root != RootState.Loading) refresh()
                }
            }
        }
    }

    private fun fail(error: AppError) = _state.update { it.copy(error = error) }

    private fun SetupState.toRoot() = when (this) {
        SetupState.NeedsProfile -> RootState.NeedsProfile
        SetupState.Unpaired -> RootState.Unpaired
        SetupState.WaitingPartner -> RootState.WaitingPartner
        SetupState.NeedsRelationshipSetup -> RootState.NeedsRelationshipSetup
        SetupState.Ready -> RootState.Ready
    }

    companion object {
        private val EMAIL = Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")

        /** Must match `minimum_password_length` in supabase/config.toml. */
        const val MIN_PASSWORD = 8

        /** Must match public.set_avatar (1 MB). */
        const val MAX_AVATAR_BYTES = 1_048_576

        /** Signed URLs last 5 minutes; renew a minute early so a screen never gets an expired one. */
        private val AVATAR_URL_RENEW = 4.minutes

        /** Production wiring used by both apps (constructor injection, no DI framework). */
        fun create(config: SupabaseConfig, secureStore: SecureStore, deviceLocale: String): AppController =
            create(config, secureStore, deviceLocale, MainScope())

        /** Android passes `viewModelScope` so work is cancelled with the ViewModel. */
        fun create(
            config: SupabaseConfig,
            secureStore: SecureStore,
            deviceLocale: String,
            scope: CoroutineScope,
        ): AppController =
            AppController(
                repository = SupabaseAccountRepository(createOurverseSupabase(config, secureStore), config.url),
                scope = scope,
                deviceLocale = { deviceLocale },
            )
    }
}
