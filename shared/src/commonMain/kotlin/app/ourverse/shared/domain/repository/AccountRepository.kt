package app.ourverse.shared.domain.repository

import app.ourverse.shared.domain.model.Bootstrap
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.domain.model.Invite
import app.ourverse.shared.domain.model.Profile
import kotlinx.coroutines.flow.Flow

enum class AuthStatus { Initializing, SignedIn, SignedOut }

/**
 * Auth + pairing operations. Implementations throw [app.ourverse.shared.core.OurverseException].
 * Every mutation takes a client-generated operation id that callers reuse when retrying.
 */
interface AccountRepository {
    val authStatus: Flow<AuthStatus>

    /** Email + password (D-007). Confirmation emails are disabled, so success means signed in. */
    suspend fun signIn(email: String, password: String)
    suspend fun signUp(email: String, password: String)
    suspend fun signOut()

    /** User id of the locally stored session (works offline); null when signed out. */
    fun currentUserId(): String?

    suspend fun bootstrap(): Bootstrap
    suspend fun upsertProfile(displayName: String, locale: String, operationId: String): Profile
    suspend fun createCouple(operationId: String): Invite
    suspend fun rotateInvite(coupleId: String, operationId: String): Invite
    suspend fun joinCouple(code: String, operationId: String): String
    suspend fun updateRelationship(
        coupleId: String,
        startedOnIso: String,
        timeZone: String,
        expectedVersion: Int,
        operationId: String,
    ): Couple
    suspend fun disconnect(coupleId: String, operationId: String)

    // Private avatar (AUTH-02, D-017): prepare a slot, upload the square JPEG, then point the profile at it.
    /** Returns the Storage path of a new upload slot (avatars/<uid>/<uuid>.jpg, valid for 1 hour). */
    suspend fun prepareAvatar(operationId: String): String
    /** A retried upload that already landed counts as success. */
    suspend fun uploadAvatar(path: String, jpeg: ByteArray)
    suspend fun setAvatar(path: String, operationId: String): Profile
    suspend fun removeAvatar(operationId: String): Profile
    /** Short-lived signed URLs for avatar paths the caller may read; unreadable paths are left out. */
    suspend fun avatarUrls(paths: List<String>): Map<String, String>

    /** SET-01: archives the space, deletes own content + identity server-side, then drops the local session. */
    suspend fun deleteAccount()
}
