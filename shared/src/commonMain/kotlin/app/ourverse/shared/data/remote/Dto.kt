package app.ourverse.shared.data.remote

import app.ourverse.shared.domain.model.Bootstrap
import app.ourverse.shared.domain.model.Couple
import app.ourverse.shared.domain.model.CoupleStatus
import app.ourverse.shared.domain.model.Invite
import app.ourverse.shared.domain.model.PartnerProfile
import app.ourverse.shared.domain.model.Profile
import app.ourverse.shared.domain.model.SetupState
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
internal data class ProfileDto(
    val id: String,
    @SerialName("display_name") val displayName: String,
    @SerialName("avatar_path") val avatarPath: String? = null,
    val locale: String = "vi",
) {
    fun toDomain() = Profile(id, displayName, avatarPath, locale)
}

@Serializable
internal data class AvatarSlotDto(val path: String)

@Serializable
internal data class PartnerDto(
    val id: String,
    @SerialName("display_name") val displayName: String,
    @SerialName("avatar_path") val avatarPath: String? = null,
) {
    fun toDomain() = PartnerProfile(id, displayName, avatarPath)
}

@Serializable
internal data class CoupleDto(
    val id: String,
    val status: CoupleStatus,
    @SerialName("started_on") val startedOn: String? = null,
    val timezone: String? = null,
    val version: Int,
) {
    fun toDomain() = Couple(id, status, startedOn, timezone, version)
}

@Serializable
internal data class InviteExpiryDto(@SerialName("expires_at") val expiresAt: String)

@Serializable
internal data class BootstrapDto(
    val state: SetupState,
    val profile: ProfileDto? = null,
    val couple: CoupleDto? = null,
    val partner: PartnerDto? = null,
    val invite: InviteExpiryDto? = null,
) {
    fun toDomain() = Bootstrap(
        state = state,
        profile = profile?.toDomain(),
        couple = couple?.toDomain(),
        partner = partner?.toDomain(),
        inviteExpiresAtIso = invite?.expiresAt,
    )
}

@Serializable
internal data class InviteDto(
    @SerialName("couple_id") val coupleId: String,
    val code: String,
    @SerialName("expires_at") val expiresAt: String,
) {
    fun toDomain() = Invite(coupleId, code, expiresAt)
}

/** join_couple returns either {"couple_id": ...} or {"error": "INVITE_INVALID" | "INVITE_EXPIRED"}. */
@Serializable
internal data class JoinResultDto(
    @SerialName("couple_id") val coupleId: String? = null,
    val error: String? = null,
)

@Serializable
internal data class CoupleEnvelopeDto(val couple: CoupleDto)
