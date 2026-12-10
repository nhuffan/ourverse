package app.ourverse.shared.domain.question

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class MyAnswer(
    val body: String,
    val version: Int,
    @SerialName("updated_at") val updatedAtIso: String,
)

/** Present only after reveal: the server never sends the partner's body earlier (Q-02). */
@Serializable
data class PartnerAnswer(
    val body: String,
    @SerialName("updated_at") val updatedAtIso: String,
)

enum class QuestionStatus {
    /** Nobody answered yet. */
    Open,
    /** Partner answered; their answer stays hidden until I answer. */
    PartnerAnswered,
    /** I answered; waiting for the partner (still editable). */
    WaitingPartner,
    /** Both answered: locked and visible to both. */
    Revealed,
}

/** One couple-day exactly as get_daily_question / submit_answer / list_question_history return it. */
@Serializable
data class DailyQuestion(
    val id: String,
    @SerialName("local_date") val localDateIso: String,
    /** Frozen at assignment: locale ("vi", "en") → text. */
    val prompt: Map<String, String>,
    val revealed: Boolean = false,
    @SerialName("revealed_at") val revealedAtIso: String? = null,
    @SerialName("my_answer") val myAnswer: MyAnswer? = null,
    @SerialName("partner_answered") val partnerAnswered: Boolean = false,
    @SerialName("partner_answer") val partnerAnswer: PartnerAnswer? = null,
) {
    fun prompt(locale: String): String = prompt[locale] ?: prompt["vi"] ?: prompt.values.firstOrNull().orEmpty()

    val status: QuestionStatus
        get() = when {
            revealed -> QuestionStatus.Revealed
            myAnswer != null -> QuestionStatus.WaitingPartner
            partnerAnswered -> QuestionStatus.PartnerAnswered
            else -> QuestionStatus.Open
        }
}

data class TodayQuestion(val todayIso: String, val question: DailyQuestion)

data class QuestionPage(val items: List<DailyQuestion>, val nextCursor: String?)

object QuestionRules {
    const val MAX_ANSWER = 2000
    const val PAGE_SIZE = 30

    /** Same rule as the server: 1–2000 characters after trimming. */
    fun isValidAnswer(body: String): Boolean = body.trim().length in 1..MAX_ANSWER
}

/** Daily question RPCs (spec §6). Implementations throw [app.ourverse.shared.core.OurverseException]. */
interface QuestionRepository {
    /** Today's question (assigning missed days lazily), or the question of [localDateIso] within history. */
    suspend fun today(localDateIso: String? = null): TodayQuestion

    /** [expectedVersion] is null for a first answer; [operationId] is reused on retry. */
    suspend fun submit(questionId: String, body: String, expectedVersion: Int?, operationId: String): DailyQuestion

    /** Newest first; cursor is the last local date of the previous page. */
    suspend fun history(cursor: String?, limit: Int): QuestionPage
}
