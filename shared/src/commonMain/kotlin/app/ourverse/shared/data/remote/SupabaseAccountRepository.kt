package app.ourverse.shared.data.remote

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.domain.model.Bootstrap
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.domain.model.Invite
import app.ourverse.shared.domain.model.Profile
import app.ourverse.shared.domain.repository.AccountRepository
import app.ourverse.shared.domain.repository.AuthStatus
import app.ourverse.shared.platform.SecureStore
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.SignOutScope
import io.github.jan.supabase.auth.exception.NoSessionFoundException
import io.github.jan.supabase.auth.SessionManager
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.exception.AuthRestException
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.auth.user.UserSession
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.logging.LogLevel
import io.github.jan.supabase.exceptions.HttpRequestException
import io.github.jan.supabase.postgrest.Postgrest
import io.github.jan.supabase.realtime.Realtime
import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.storage.Storage
import io.github.jan.supabase.storage.storage
import io.ktor.http.ContentType
import kotlin.time.Duration.Companion.minutes
import io.github.jan.supabase.exceptions.RestException
import io.ktor.client.plugins.HttpRequestTimeoutException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

data class SupabaseConfig(val url: String, val publishableKey: String)

private val json = Json { ignoreUnknownKeys = true }

/** Persists the auth session only in platform secure storage (spec §7). */
internal class SecureSessionManager(private val store: SecureStore) : SessionManager {
    override suspend fun saveSession(session: UserSession) =
        store.put(KEY, json.encodeToString(UserSession.serializer(), session))

    override suspend fun loadSession(): UserSession =
        store.get(KEY)?.let { runCatching { json.decodeFromString(UserSession.serializer(), it) }.getOrNull() }
            ?: throw NoSessionFoundException()

    override suspend fun deleteSession() = store.remove(KEY)

    private companion object { const val KEY = "ourverse.auth.session" }
}

fun createOurverseSupabase(config: SupabaseConfig, secureStore: SecureStore): SupabaseClient =
    createSupabaseClient(config.url, config.publishableKey) {
        // Keep request/realtime details (ids, payload kinds) out of device logs.
        defaultLogLevel = LogLevel.WARNING
        install(Auth) {
            sessionManager = SecureSessionManager(secureStore)
            alwaysAutoRefresh = true
            autoLoadFromStorage = true
        }
        install(Postgrest)
        install(Storage)
        // Invalidation signals only (spec §8); the socket is opened by SyncCoordinator while in foreground.
        install(Realtime)
    }

/** Signed avatar URLs; AppController renews them before they run out. */
internal val AVATAR_URL_TTL = 5.minutes

/** Storage may answer with a path relative to /storage/v1. */
internal fun absoluteStorageUrl(supabaseUrl: String, url: String): String = when {
    url.startsWith("http") -> url
    else -> supabaseUrl.trimEnd('/') + "/storage/v1/" + url.trimStart('/')
}

/** Must match public.delete_account; guards against an accidental call. */
private const val DELETE_CONFIRMATION = "DELETE_MY_ACCOUNT"

class SupabaseAccountRepository(
    private val client: SupabaseClient,
    private val supabaseUrl: String,
) : AccountRepository {

    override val authStatus: Flow<AuthStatus> = client.auth.sessionStatus
        .map {
            when (it) {
                is SessionStatus.Authenticated -> AuthStatus.SignedIn
                is SessionStatus.Initializing -> AuthStatus.Initializing
                else -> AuthStatus.SignedOut
            }
        }
        .distinctUntilChanged()

    override suspend fun signIn(email: String, password: String) = call {
        client.auth.signInWith(Email) {
            this.email = email
            this.password = password
        }
    }

    override suspend fun signUp(email: String, password: String) {
        call {
            client.auth.signUpWith(Email) {
                this.email = email
                this.password = password
            }
        }
    }

    override suspend fun signOut() = call { client.auth.signOut() }

    override fun currentUserId(): String? = client.auth.currentSessionOrNull()?.user?.id

    override suspend fun bootstrap(): Bootstrap = rpc<BootstrapDto>("get_bootstrap").toDomain()

    override suspend fun upsertProfile(displayName: String, locale: String, operationId: String): Profile =
        rpc<ProfileDto>("upsert_profile", buildJsonObject {
            put("p_display_name", displayName)
            put("p_locale", locale)
            put("p_operation_id", operationId)
        }).toDomain()

    override suspend fun createCouple(operationId: String): Invite =
        rpc<InviteDto>("create_couple", buildJsonObject { put("p_operation_id", operationId) }).toDomain()

    override suspend fun rotateInvite(coupleId: String, operationId: String): Invite =
        rpc<InviteDto>("rotate_invite", buildJsonObject {
            put("p_couple_id", coupleId)
            put("p_operation_id", operationId)
        }).toDomain()

    override suspend fun joinCouple(code: String, operationId: String): String {
        val result = rpc<JoinResultDto>("join_couple", buildJsonObject {
            put("p_code", code)
            put("p_operation_id", operationId)
        })
        result.error?.let { throw OurverseException(AppError(ErrorCode.fromServer(it))) }
        return result.coupleId ?: throw OurverseException(AppError(ErrorCode.UNKNOWN, "EMPTY_JOIN_RESULT"))
    }

    override suspend fun updateRelationship(
        coupleId: String,
        startedOnIso: String,
        timeZone: String,
        expectedVersion: Int,
        operationId: String,
    ): Couple = rpc<CoupleEnvelopeDto>("update_relationship", buildJsonObject {
        put("p_couple_id", coupleId)
        put("p_started_on", startedOnIso)
        put("p_timezone", timeZone)
        put("p_expected_version", expectedVersion)
        put("p_operation_id", operationId)
    }).couple.toDomain()

    override suspend fun disconnect(coupleId: String, operationId: String) {
        rpc<JsonObject>("disconnect", buildJsonObject {
            put("p_couple_id", coupleId)
            put("p_operation_id", operationId)
        })
    }

    override suspend fun prepareAvatar(operationId: String): String =
        rpc<AvatarSlotDto>("prepare_avatar", buildJsonObject { put("p_operation_id", operationId) }).path

    override suspend fun uploadAvatar(path: String, jpeg: ByteArray) {
        try {
            call {
                client.storage.from(SupabaseDiaryRepository.BUCKET).upload(path, jpeg) {
                    upsert = false
                    contentType = ContentType.Image.JPEG
                }
            }
        } catch (e: OurverseException) {
            // A retry after a lost response: the object is already there.
            val cause = e.cause
            if (cause is RestException && (cause.statusCode == 409 || cause.error.contains("Duplicate", true))) return
            throw e
        }
    }

    override suspend fun setAvatar(path: String, operationId: String): Profile =
        rpc<ProfileDto>("set_avatar", buildJsonObject {
            put("p_path", path)
            put("p_operation_id", operationId)
        }).toDomain()

    override suspend fun removeAvatar(operationId: String): Profile =
        rpc<ProfileDto>("remove_avatar", buildJsonObject { put("p_operation_id", operationId) }).toDomain()

    override suspend fun avatarUrls(paths: List<String>): Map<String, String> {
        if (paths.isEmpty()) return emptyMap()
        return call { client.storage.from(SupabaseDiaryRepository.BUCKET).createSignedUrls(AVATAR_URL_TTL, paths) }
            .filter { it.error == null && it.signedURL.isNotBlank() }
            .associate { it.path to absoluteStorageUrl(supabaseUrl, it.signedURL) }
    }

    override suspend fun deleteAccount() {
        rpc<JsonObject>("delete_account", buildJsonObject { put("p_confirmation", DELETE_CONFIRMATION) })
        // The server already removed the identity, so a remote sign-out would fail; drop the local session only.
        runCatching { client.auth.signOut(SignOutScope.LOCAL) }
        runCatching { client.auth.clearSession() }
    }

    private suspend inline fun <reified T> rpc(name: String, params: JsonObject = JsonObject(emptyMap())): T =
        call { json.decodeFromString<T>(client.postgrest.rpc(name, params).data) }

    private suspend inline fun <T> call(block: () -> T): T =
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: OurverseException) {
            throw e
        } catch (e: Throwable) {
            throw OurverseException(mapThrowable(e), e)
        }
}

internal fun mapThrowable(e: Throwable): AppError = when (e) {
    is PostgrestRestException -> ServerErrorMapper.map(sqlState = e.code, message = e.error, detail = (e.details as? JsonPrimitive)?.contentOrNull)
    is AuthRestException -> ServerErrorMapper.mapAuth(e.error)
    is HttpRequestException, is HttpRequestTimeoutException -> AppError(ErrorCode.NETWORK)
    // Storage API (diary photos): RLS denial, size cap, auth.
    is RestException -> when (e.statusCode) {
        401 -> AppError(ErrorCode.UNAUTHENTICATED)
        403 -> AppError(ErrorCode.FORBIDDEN)
        413 -> AppError(ErrorCode.INVALID_INPUT, "MEDIA_SIZE")
        in 500..599 -> AppError(ErrorCode.NETWORK)
        else -> AppError(ErrorCode.UNKNOWN, "HTTP_${e.statusCode}")
    }
    else -> AppError(ErrorCode.UNKNOWN)
}

/** Pure mapping, unit-tested in commonTest. */
object ServerErrorMapper {
    fun map(sqlState: String?, message: String?, detail: String?): AppError = when (sqlState) {
        "P0001" -> AppError(ErrorCode.fromServer(message), detail?.takeIf { it.isNotBlank() })
        "42501" -> AppError(ErrorCode.FORBIDDEN)
        "PGRST301", "PGRST302" -> AppError(ErrorCode.UNAUTHENTICATED)
        else -> AppError(ErrorCode.UNKNOWN, sqlState)
    }

    /** GoTrue error codes, e.g. invalid_credentials, user_already_exists, weak_password, over_request_rate_limit. */
    fun mapAuth(error: String?): AppError = when {
        error == null -> AppError(ErrorCode.UNKNOWN)
        error.contains("rate_limit") -> AppError(ErrorCode.RATE_LIMITED)
        error == "invalid_credentials" -> AppError(ErrorCode.INVALID_INPUT, "CREDENTIALS")
        error == "user_already_exists" || error == "email_exists" -> AppError(ErrorCode.INVALID_INPUT, "EMAIL_TAKEN")
        error == "weak_password" -> AppError(ErrorCode.INVALID_INPUT, "PASSWORD_WEAK")
        error == "signup_disabled" || error == "email_provider_disabled" -> AppError(ErrorCode.FORBIDDEN)
        error == "validation_failed" || error == "email_address_invalid" ->
            AppError(ErrorCode.INVALID_INPUT, "EMAIL_INVALID")
        error == "session_not_found" || error == "refresh_token_not_found" -> AppError(ErrorCode.UNAUTHENTICATED)
        else -> AppError(ErrorCode.UNKNOWN, error)
    }
}
