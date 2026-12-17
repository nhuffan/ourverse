package app.ourverse.shared.presentation

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.data.local.BootstrapCache
import app.ourverse.shared.data.remote.ServerErrorMapper
import app.ourverse.shared.domain.model.Bootstrap
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.domain.model.CoupleStatus
import app.ourverse.shared.domain.model.Invite
import app.ourverse.shared.domain.model.InviteRules
import app.ourverse.shared.domain.model.PartnerProfile
import app.ourverse.shared.domain.model.Profile
import app.ourverse.shared.domain.model.SetupState
import app.ourverse.shared.domain.repository.AccountRepository
import app.ourverse.shared.domain.repository.AuthStatus
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Clock
import kotlin.time.Instant

private class FakeRepo : AccountRepository {
    override val authStatus = MutableStateFlow(AuthStatus.SignedOut)
    var bootstrap = Bootstrap(SetupState.NeedsProfile, null, null, null, null)
    var nextFailure: AppError? = null
    val operationIds = mutableListOf<Pair<String, String>>()
    var signedInAs: String? = null
    var signedUpAs: String? = null
    /** Simulate the SDK publishing the session while the auth call is still in flight. */
    var slowAfterAuth = false

    private fun maybeFail() { nextFailure?.let { nextFailure = null; throw OurverseException(it) } }

    override suspend fun signIn(email: String, password: String) { maybeFail(); signedInAs = email; publishSession() }
    override suspend fun signUp(email: String, password: String) { maybeFail(); signedUpAs = email; publishSession() }
    private suspend fun publishSession() { authStatus.value = AuthStatus.SignedIn; if (slowAfterAuth) delay(500) }
    override suspend fun signOut() { authStatus.value = AuthStatus.SignedOut }
    override fun currentUserId(): String? = if (authStatus.value == AuthStatus.SignedIn) "me" else null
    override suspend fun bootstrap(): Bootstrap { bootstrapCalls++; maybeFail(); if (slowBootstrap) delay(500); return bootstrap }
    var slowBootstrap = false

    override suspend fun upsertProfile(displayName: String, locale: String, operationId: String): Profile {
        operationIds += "profile" to operationId
        maybeFail()
        val p = Profile("me", displayName, null, locale)
        bootstrap = bootstrap.copy(state = SetupState.Unpaired, profile = p)
        return p
    }

    override suspend fun createCouple(operationId: String): Invite {
        operationIds += "create" to operationId
        maybeFail()
        bootstrap = bootstrap.copy(
            state = SetupState.WaitingPartner,
            couple = Couple("c1", CoupleStatus.pending, null, null, 1),
            inviteExpiresAtIso = "2026-12-10T12:00:00Z",
        )
        return Invite("c1", "K7Q2MX", "2026-12-10T12:00:00Z")
    }

    override suspend fun rotateInvite(coupleId: String, operationId: String) = Invite(coupleId, "NEW222", "x")

    override suspend fun joinCouple(code: String, operationId: String): String {
        operationIds += "join:$code" to operationId
        maybeFail()
        bootstrap = bootstrap.copy(
            state = SetupState.NeedsRelationshipSetup,
            couple = Couple("c1", CoupleStatus.active, null, null, 2),
            partner = PartnerProfile("p", "Minh", null),
        )
        return "c1"
    }

    override suspend fun updateRelationship(
        coupleId: String, startedOnIso: String, timeZone: String, expectedVersion: Int, operationId: String,
    ): Couple {
        maybeFail()
        val c = Couple(coupleId, CoupleStatus.active, startedOnIso, timeZone, expectedVersion + 1)
        bootstrap = bootstrap.copy(state = SetupState.Ready, couple = c)
        return c
    }

    override suspend fun disconnect(coupleId: String, operationId: String) {
        bootstrap = bootstrap.copy(state = SetupState.Unpaired, couple = null, partner = null)
    }

    // ---- avatar
    var slots = 0
    private val slotByOperation = mutableMapOf<String, String>()
    val uploads = mutableMapOf<String, ByteArray>()
    val urlRequests = mutableListOf<List<String>>()
    var failSetWith: AppError? = null

    override suspend fun prepareAvatar(operationId: String): String {
        operationIds += "prepare" to operationId
        maybeFail()
        // Same operation → same slot, like the server receipt.
        return slotByOperation.getOrPut(operationId) { "avatars/me/slot-${++slots}.jpg" }
    }

    override suspend fun uploadAvatar(path: String, jpeg: ByteArray) { maybeFail(); uploads.getOrPut(path) { jpeg } }

    override suspend fun setAvatar(path: String, operationId: String): Profile {
        operationIds += "set" to operationId
        failSetWith?.let { failSetWith = null; throw OurverseException(it) }
        val p = bootstrap.profile!!.copy(avatarPath = path)
        bootstrap = bootstrap.copy(profile = p)
        return p
    }

    override suspend fun removeAvatar(operationId: String): Profile {
        val p = bootstrap.profile!!.copy(avatarPath = null)
        bootstrap = bootstrap.copy(profile = p)
        return p
    }

    override suspend fun avatarUrls(paths: List<String>): Map<String, String> {
        urlRequests += paths
        return paths.associateWith { "https://signed/$it?n=${urlRequests.size}" }
    }

    var deleted = 0
    var bootstrapCalls = 0
    override suspend fun deleteAccount() {
        maybeFail()
        deleted++
        authStatus.value = AuthStatus.SignedOut
    }
}

private class FixedClock(private val i: Instant) : Clock { override fun now() = i }

private class MovableClock(var now: Instant) : Clock { override fun now() = now }

@OptIn(ExperimentalCoroutinesApi::class)
class AppControllerTest {
    private fun TestScope.controller(repo: FakeRepo, cache: BootstrapCache? = null) = AppController(
        repository = repo,
        scope = TestScope(StandardTestDispatcher(testScheduler)),
        clock = FixedClock(Instant.parse("2026-12-09T05:00:00Z")),
        bootstrapCache = cache,
    )

    private class MemoryBootstrapCache : BootstrapCache {
        val rows = mutableMapOf<String, Bootstrap>()
        override fun loadBootstrap(userId: String) = rows[userId]
        override fun saveBootstrap(userId: String, bootstrap: Bootstrap) { rows[userId] = bootstrap }
        override fun purgeBootstrapExcept(userId: String) { rows.keys.retainAll(setOf(userId)) }
    }

    @Test
    fun coldStartOfflineOpensCachedStateAsStale() = runTest {
        val ready = Bootstrap(
            SetupState.Ready, Profile("me", "Minh", null, "vi"),
            Couple("c1", CoupleStatus.active, "2026-12-01", "Asia/Ho_Chi_Minh", 3), PartnerProfile("p", "Lan", null), null,
        )
        val cache = MemoryBootstrapCache().apply { rows["someone-else"] = ready.copy(profile = Profile("x", "X", null, "vi")) }
        val repo = FakeRepo().apply { authStatus.value = AuthStatus.SignedIn; bootstrap = ready }
        val online = controller(repo, cache); advanceUntilIdle()
        assertEquals(RootState.Ready, online.state.value.root)
        assertEquals(setOf("me"), cache.rows.keys, "only the signed-in user's bootstrap is kept")

        val offlineRepo = FakeRepo().apply { authStatus.value = AuthStatus.SignedIn; nextFailure = AppError(ErrorCode.NETWORK) }
        val offline = controller(offlineRepo, cache); advanceUntilIdle()
        assertEquals(RootState.Ready, offline.state.value.root)
        assertTrue(offline.state.value.stale)
        assertEquals("Lan", offline.state.value.partner?.displayName)
    }

    @Test
    fun offlineWithoutCacheStaysLoadingWithError() = runTest {
        val repo = FakeRepo().apply { authStatus.value = AuthStatus.SignedIn; nextFailure = AppError(ErrorCode.NETWORK) }
        val c = controller(repo, MemoryBootstrapCache()); advanceUntilIdle()
        assertEquals(RootState.Loading, c.state.value.root)
        assertEquals(ErrorCode.NETWORK, c.state.value.error?.code)
    }

    @Test
    fun fullOnboardingFlowReachesReady() = runTest {
        val repo = FakeRepo()
        val c = controller(repo)
        advanceUntilIdle()
        assertEquals(RootState.SignedOut, c.state.value.root)

        c.signUp("  an@example.com ", "correct horse"); advanceUntilIdle()
        assertEquals("an@example.com", repo.signedUpAs, "email trimmed before sending")
        assertEquals(RootState.NeedsProfile, c.state.value.root)

        c.saveProfile("  An "); advanceUntilIdle()
        assertEquals(RootState.Unpaired, c.state.value.root)
        assertEquals("An", c.state.value.profile?.displayName)

        c.joinSpace("k7q-2mx"); advanceUntilIdle()
        assertEquals("join:K7Q2MX", repo.operationIds.last().first, "code normalised before sending")
        assertEquals(RootState.NeedsRelationshipSetup, c.state.value.root)
        assertEquals("Minh", c.state.value.partner?.displayName)

        c.saveRelationship("2023-07-10", "Asia/Ho_Chi_Minh"); advanceUntilIdle()
        assertEquals(RootState.Ready, c.state.value.root)
    }

    @Test
    fun creatorSeesInviteCodeWhileWaiting() = runTest {
        val repo = FakeRepo().apply { authStatus.value = AuthStatus.SignedIn }
        repo.bootstrap = Bootstrap(SetupState.Unpaired, Profile("me", "Minh", null, "vi"), null, null, null)
        val c = controller(repo); advanceUntilIdle()
        c.createSpace(); advanceUntilIdle()
        assertEquals(RootState.WaitingPartner, c.state.value.root)
        assertEquals("K7Q2MX", c.state.value.inviteCode)
        assertEquals("2026-12-10T12:00:00Z", c.state.value.inviteExpiresAtIso)
    }

    @Test
    fun networkRetryReusesOperationIdButValidationErrorDoesNot() = runTest {
        val repo = FakeRepo().apply { authStatus.value = AuthStatus.SignedIn }
        repo.bootstrap = Bootstrap(SetupState.Unpaired, Profile("me", "Minh", null, "vi"), null, null, null)
        val c = controller(repo); advanceUntilIdle()

        repo.nextFailure = AppError(ErrorCode.NETWORK)
        c.joinSpace("ABCDEF"); advanceUntilIdle()
        assertEquals(ErrorCode.NETWORK, c.state.value.error?.code)
        c.joinSpace("ABCDEF"); advanceUntilIdle()
        assertEquals(repo.operationIds[0].second, repo.operationIds[1].second, "retry after NETWORK keeps the id")

        repo.bootstrap = repo.bootstrap.copy(state = SetupState.Unpaired, couple = null)
        repo.nextFailure = AppError(ErrorCode.INVITE_EXPIRED)
        c.joinSpace("ZZZZZZ"); advanceUntilIdle()
        c.joinSpace("ZZZZZZ"); advanceUntilIdle()
        val ids = repo.operationIds.filter { it.first == "join:ZZZZZZ" }.map { it.second }
        assertTrue(ids[0] != ids[1], "non-retriable error discards the id")
    }

    @Test
    fun clientSideValidation() = runTest {
        val repo = FakeRepo()
        val c = controller(repo); advanceUntilIdle()
        c.signIn("not-an-email", "long enough"); advanceUntilIdle()
        assertEquals(AppError(ErrorCode.INVALID_INPUT, "EMAIL_INVALID"), c.state.value.error)
        c.signUp("an@example.com", "short"); advanceUntilIdle()
        assertEquals(AppError(ErrorCode.INVALID_INPUT, "PASSWORD_SHORT"), c.state.value.error)
        assertNull(repo.signedInAs)
        assertNull(repo.signedUpAs)

        repo.authStatus.value = AuthStatus.SignedIn; advanceUntilIdle()
        c.saveProfile(" ".repeat(3)); advanceUntilIdle()
        assertEquals("DISPLAY_NAME_LENGTH", c.state.value.error?.detail)
        c.saveProfile("x".repeat(51)); advanceUntilIdle()
        assertEquals("DISPLAY_NAME_LENGTH", c.state.value.error?.detail)
        assertTrue(repo.operationIds.isEmpty())
    }

    @Test
    fun futureStartDateRejectedLocally() = runTest {
        val repo = FakeRepo().apply { authStatus.value = AuthStatus.SignedIn }
        repo.bootstrap = Bootstrap(
            SetupState.NeedsRelationshipSetup, Profile("me", "An", null, "vi"),
            Couple("c1", CoupleStatus.active, null, null, 2), null, null,
        )
        val c = controller(repo); advanceUntilIdle()
        c.saveRelationship("2026-12-10", "Asia/Ho_Chi_Minh"); advanceUntilIdle()
        assertEquals("FUTURE_DATE", c.state.value.error?.detail)
        assertEquals(RootState.NeedsRelationshipSetup, c.state.value.root)
    }

    @Test
    fun unauthenticatedErrorSignsOut() = runTest {
        val repo = FakeRepo().apply { authStatus.value = AuthStatus.SignedIn }
        repo.nextFailure = AppError(ErrorCode.UNAUTHENTICATED)
        val c = controller(repo); advanceUntilIdle()
        assertEquals(RootState.SignedOut, c.state.value.root)
    }

    @Test
    fun serverErrorMapping() {
        assertEquals(AppError(ErrorCode.COUPLE_FULL), ServerErrorMapper.map("P0001", "COUPLE_FULL", ""))
        assertEquals(AppError(ErrorCode.INVALID_INPUT, "FUTURE_DATE"), ServerErrorMapper.map("P0001", "INVALID_INPUT", "FUTURE_DATE"))
        assertEquals(ErrorCode.UNKNOWN, ServerErrorMapper.map("P0001", "SOMETHING_NEW", null).code)
        assertEquals(ErrorCode.FORBIDDEN, ServerErrorMapper.map("42501", "permission denied", null).code)
        assertEquals(ErrorCode.RATE_LIMITED, ServerErrorMapper.mapAuth("over_email_send_rate_limit").code)
        assertEquals("CREDENTIALS", ServerErrorMapper.mapAuth("invalid_credentials").detail)
        assertEquals("EMAIL_TAKEN", ServerErrorMapper.mapAuth("user_already_exists").detail)
        assertEquals("PASSWORD_WEAK", ServerErrorMapper.mapAuth("weak_password").detail)
    }

    @Test
    fun wrongPasswordStaysSignedOutWithError() = runTest {
        val repo = FakeRepo()
        val c = controller(repo); advanceUntilIdle()
        repo.nextFailure = AppError(ErrorCode.INVALID_INPUT, "CREDENTIALS")
        c.signIn("an@example.com", "wrong password"); advanceUntilIdle()
        assertEquals(RootState.SignedOut, c.state.value.root)
        assertEquals("CREDENTIALS", c.state.value.error?.detail)
        assertTrue(!c.state.value.busy)
    }

    /** Real SDK emits SignedIn before signUp/signIn returns (seen against hosted Supabase). */
    @Test
    fun signedInEmittedBeforeAuthCallReturnsStillLoadsBootstrap() = runTest {
        val repo = FakeRepo().apply { slowAfterAuth = true }
        val c = controller(repo); advanceUntilIdle()
        c.signUp("an@example.com", "correct horse"); advanceUntilIdle()
        assertEquals(RootState.NeedsProfile, c.state.value.root)
        assertTrue(!c.state.value.busy)
    }

    @Test
    fun inviteNormalisationMatchesServer() {
        assertEquals("K7Q2MX", InviteRules.normalize(" k7q-2mx "))
        assertTrue(InviteRules.isWellFormed("k7q 2mx"))
        assertTrue(!InviteRules.isWellFormed("K7Q2M"))
    }

    @Test
    fun deleteAccountSignsOutAndKeepsOperationOnNetworkFailure() = runTest {
        val repo = FakeRepo().apply {
            bootstrap = Bootstrap(
                SetupState.Ready, Profile("me", "Minh", null, "vi"),
                Couple("c1", CoupleStatus.active, "2026-12-01", "Asia/Ho_Chi_Minh", 3), PartnerProfile("p", "Lan", null), null,
            )
            authStatus.value = AuthStatus.SignedIn
        }
        val c = controller(repo)
        advanceUntilIdle()
        assertEquals(RootState.Ready, c.state.value.root)

        repo.nextFailure = AppError(ErrorCode.NETWORK)
        c.deleteAccount(); advanceUntilIdle()
        assertEquals(RootState.Ready, c.state.value.root)
        assertEquals(ErrorCode.NETWORK, c.state.value.error?.code)

        c.deleteAccount(); advanceUntilIdle()
        assertEquals(1, repo.deleted)
        assertEquals(RootState.SignedOut, c.state.value.root)
        assertNull(c.state.value.profile)
    }

    @Test
    fun refreshDuringInFlightCallRunsAfterwardsInsteadOfBeingDropped() = runTest {
        val repo = FakeRepo().apply {
            bootstrap = Bootstrap(
                SetupState.Ready, Profile("me", "Minh", null, "vi"),
                Couple("c1", CoupleStatus.active, "2026-12-01", "Asia/Ho_Chi_Minh", 3), PartnerProfile("p", "Lan", null), null,
            )
            authStatus.value = AuthStatus.SignedIn
        }
        val c = controller(repo)
        advanceUntilIdle()
        val before = repo.bootstrapCalls
        repo.slowBootstrap = true
        c.refresh()
        testScheduler.advanceTimeBy(100)
        c.refresh() // e.g. a realtime signal while the first refresh is still running
        advanceUntilIdle()
        assertEquals(before + 2, repo.bootstrapCalls)
    }

    // ---- private avatar (AUTH-02)

    private fun readyRepo(partnerAvatar: String? = null) = FakeRepo().apply {
        bootstrap = Bootstrap(
            SetupState.Ready, Profile("me", "Minh", null, "vi"),
            Couple("c1", CoupleStatus.active, "2026-12-01", "Asia/Ho_Chi_Minh", 3), PartnerProfile("p", "Lan", partnerAvatar), null,
        )
        authStatus.value = AuthStatus.SignedIn
    }

    private fun TestScope.avatarController(repo: FakeRepo, clock: Clock) = AppController(
        repository = repo,
        scope = TestScope(StandardTestDispatcher(testScheduler)),
        clock = clock,
    )

    @Test
    fun setAvatarUploadsIntoSlotAndShowsSignedUrl() = runTest {
        val repo = readyRepo()
        val c = controller(repo)
        advanceUntilIdle()
        val jpeg = ByteArray(2000) { it.toByte() }

        c.setAvatar(jpeg); advanceUntilIdle()

        val path = c.state.value.profile?.avatarPath
        assertEquals("avatars/me/slot-1.jpg", path)
        assertTrue(repo.uploads[path]!!.contentEquals(jpeg))
        assertEquals("https://signed/$path?n=1", c.state.value.avatarUrls[path])
        assertNull(c.state.value.error)
    }

    @Test
    fun avatarRetryReusesOperationsButAnotherPhotoDoesNot() = runTest {
        val repo = readyRepo()
        val c = controller(repo)
        advanceUntilIdle()
        val photo = ByteArray(500) { 1 }

        repo.failSetWith = AppError(ErrorCode.NETWORK)
        c.setAvatar(photo); advanceUntilIdle()
        assertEquals(ErrorCode.NETWORK, c.state.value.error?.code)
        c.setAvatar(photo); advanceUntilIdle()
        val prepares = repo.operationIds.filter { it.first == "prepare" }.map { it.second }
        val sets = repo.operationIds.filter { it.first == "set" }.map { it.second }
        assertEquals(1, prepares.distinct().size, "same photo → same prepare operation")
        assertEquals(1, sets.distinct().size, "same photo → same set operation")
        assertEquals("avatars/me/slot-1.jpg", c.state.value.profile?.avatarPath)

        // A definitive failure forgets both operations, and a different photo starts fresh.
        repo.failSetWith = AppError(ErrorCode.INVALID_INPUT, "AVATAR_EXPIRED")
        c.setAvatar(photo); advanceUntilIdle()
        c.setAvatar(ByteArray(500) { 2 }); advanceUntilIdle()
        assertEquals(3, repo.operationIds.filter { it.first == "prepare" }.map { it.second }.distinct().size)
        assertEquals(3, repo.operationIds.filter { it.first == "set" }.map { it.second }.distinct().size)
    }

    @Test
    fun oversizedOrEmptyAvatarIsRejectedLocally() = runTest {
        val repo = readyRepo()
        val c = controller(repo)
        advanceUntilIdle()
        c.setAvatar(ByteArray(AppController.MAX_AVATAR_BYTES + 1)); advanceUntilIdle()
        assertEquals("AVATAR_TYPE", c.state.value.error?.detail)
        c.setAvatar(ByteArray(0)); advanceUntilIdle()
        assertTrue(repo.operationIds.none { it.first == "prepare" })
    }

    @Test
    fun removeAvatarDropsPathAndUrl() = runTest {
        val repo = readyRepo()
        val c = controller(repo)
        advanceUntilIdle()
        c.setAvatar(ByteArray(10) { 3 }); advanceUntilIdle()
        assertEquals(1, c.state.value.avatarUrls.size)

        c.removeAvatar(); advanceUntilIdle()
        assertNull(c.state.value.profile?.avatarPath)
        assertTrue(c.state.value.avatarUrls.isEmpty())
    }

    @Test
    fun avatarUrlsAreRenewedBeforeTheyRunOutAndClearedOnSignOut() = runTest {
        val repo = readyRepo(partnerAvatar = "avatars/p/a.jpg")
        val clock = MovableClock(Instant.parse("2026-12-09T05:00:00Z"))
        val c = avatarController(repo, clock)
        advanceUntilIdle()
        assertEquals(listOf(listOf("avatars/p/a.jpg")), repo.urlRequests)
        assertEquals("https://signed/avatars/p/a.jpg?n=1", c.state.value.avatarUrls["avatars/p/a.jpg"])

        clock.now = Instant.parse("2026-12-09T05:03:00Z")
        c.loadAvatars(); advanceUntilIdle()
        assertEquals(1, repo.urlRequests.size, "a fresh URL is kept")

        clock.now = Instant.parse("2026-12-09T05:04:00Z")
        c.loadAvatars(); advanceUntilIdle()
        assertEquals("https://signed/avatars/p/a.jpg?n=2", c.state.value.avatarUrls["avatars/p/a.jpg"])

        c.signOut(); advanceUntilIdle()
        assertTrue(c.state.value.avatarUrls.isEmpty())
    }
}
