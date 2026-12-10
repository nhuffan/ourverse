package app.ourverse.shared.domain.model

import kotlinx.serialization.Serializable

/** Server-derived setup state (get_bootstrap). Loading / SignedOut are client-only, see RootState. */
@Serializable
enum class SetupState { NeedsProfile, Unpaired, WaitingPartner, NeedsRelationshipSetup, Ready }

@Serializable
enum class CoupleStatus { pending, active, disconnected }

@Serializable
data class Profile(
    val id: String,
    val displayName: String,
    val avatarPath: String?,
    val locale: String,
)

/** Safe partner view: no email or auth metadata. */
@Serializable
data class PartnerProfile(
    val id: String,
    val displayName: String,
    val avatarPath: String?,
)

@Serializable
data class Couple(
    val id: String,
    val status: CoupleStatus,
    val startedOnIso: String?,
    val timeZone: String?,
    val version: Int,
)

@Serializable
data class Bootstrap(
    val state: SetupState,
    val profile: Profile?,
    val couple: Couple?,
    val partner: PartnerProfile?,
    val inviteExpiresAtIso: String?,
)

data class Invite(
    val coupleId: String,
    val code: String,
    val expiresAtIso: String,
)

object ProfileRules {
    const val MAX_NAME = 50
    fun normalizeName(raw: String): String = raw.trim()
    fun isValidName(raw: String): Boolean = normalizeName(raw).length in 1..MAX_NAME
}

object InviteRules {
    /** Same normalisation as the server: drop spaces and dashes, uppercase. */
    fun normalize(raw: String): String = raw.filterNot { it.isWhitespace() || it == '-' }.uppercase()
    fun isWellFormed(raw: String): Boolean = normalize(raw).let { it.length == 6 && it.all(Char::isLetterOrDigit) }
}
