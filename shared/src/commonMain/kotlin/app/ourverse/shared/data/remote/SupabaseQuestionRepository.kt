package app.ourverse.shared.data.remote

import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.domain.question.DailyQuestion
import app.ourverse.shared.domain.question.QuestionPage
import app.ourverse.shared.domain.question.QuestionRepository
import app.ourverse.shared.domain.question.TodayQuestion
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.postgrest.postgrest
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private val json = Json { ignoreUnknownKeys = true }

@Serializable
private data class TodayDto(val today: String, val question: DailyQuestion)

@Serializable
private data class QuestionEnvelopeDto(val question: DailyQuestion)

@Serializable
private data class HistoryDto(val items: List<DailyQuestion>, @SerialName("next_cursor") val nextCursor: String? = null)

class SupabaseQuestionRepository(private val client: SupabaseClient) : QuestionRepository {
    override suspend fun today(localDateIso: String?): TodayQuestion =
        rpc<TodayDto>("get_daily_question", buildJsonObject { put("p_local_date", localDateIso) })
            .let { TodayQuestion(it.today, it.question) }

    override suspend fun submit(questionId: String, body: String, expectedVersion: Int?, operationId: String): DailyQuestion =
        rpc<QuestionEnvelopeDto>("submit_answer", buildJsonObject {
            put("p_daily_question_id", questionId)
            put("p_body", body)
            put("p_expected_version", expectedVersion)
            put("p_operation_id", operationId)
        }).question

    override suspend fun history(cursor: String?, limit: Int): QuestionPage =
        rpc<HistoryDto>("list_question_history", buildJsonObject {
            put("p_cursor", cursor)
            put("p_limit", limit)
        }).let { QuestionPage(it.items, it.nextCursor) }

    private suspend inline fun <reified T> rpc(name: String, params: JsonObject): T =
        try {
            json.decodeFromString<T>(client.postgrest.rpc(name, params).data)
        } catch (e: CancellationException) {
            throw e
        } catch (e: OurverseException) {
            throw e
        } catch (e: Throwable) {
            throw OurverseException(mapThrowable(e), e)
        }
}
