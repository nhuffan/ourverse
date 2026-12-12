package app.ourverse.shared.presentation

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.data.local.QuestionCache
import app.ourverse.shared.domain.question.DailyQuestion
import app.ourverse.shared.domain.question.MyAnswer
import app.ourverse.shared.domain.question.PartnerAnswer
import app.ourverse.shared.domain.question.QuestionPage
import app.ourverse.shared.domain.question.QuestionRepository
import app.ourverse.shared.domain.question.QuestionStatus
import app.ourverse.shared.domain.question.TodayQuestion
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Clock
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

private const val U = "user-a"
private const val C = "couple-1"

private class QClock(var now: Instant) : Clock { override fun now() = now }

private fun day(id: String, date: String, mine: MyAnswer? = null, partner: Boolean = false, revealed: Boolean = false) =
    DailyQuestion(
        id = id, localDateIso = date, prompt = mapOf("vi" to "Câu $id", "en" to "Question $id"),
        revealed = revealed, myAnswer = mine, partnerAnswered = partner || revealed,
        partnerAnswer = if (revealed) PartnerAnswer("partner", "t") else null,
    )

/** Server double with receipts keyed by operation id and version checks like submit_answer. */
private class FakeQuestionRepo : QuestionRepository {
    var todayIso = "2026-12-10"
    val days = mutableListOf(day("q3", "2026-12-10"), day("q2", "2026-12-09"), day("q1", "2026-12-08"))
    val calls = mutableListOf<String>()
    val failures = ArrayDeque<Pair<String, AppError>>()
    val receipts = mutableMapOf<String, Pair<String, DailyQuestion>>()
    var partnerAnswersOnSubmit = false

    private fun maybeFail(op: String) {
        if (failures.firstOrNull()?.first == op) throw OurverseException(failures.removeFirst().second)
    }

    override suspend fun today(localDateIso: String?): TodayQuestion {
        calls += "today"
        maybeFail("today")
        return TodayQuestion(todayIso, days.first { it.localDateIso == todayIso })
    }

    override suspend fun submit(questionId: String, body: String, expectedVersion: Int?, operationId: String): DailyQuestion {
        calls += "submit:$operationId"
        receipts[operationId]?.let { (b, q) ->
            if (b != body) throw OurverseException(AppError(ErrorCode.INVALID_INPUT, "OPERATION_ID_REUSED"))
            return q
        }
        maybeFail("submit")
        val i = days.indexOfFirst { it.id == questionId }
        val current = days[i]
        if (current.revealed) throw OurverseException(AppError(ErrorCode.QUESTION_LOCKED))
        if (expectedVersion != current.myAnswer?.version) throw OurverseException(AppError(ErrorCode.CONFLICT, "VERSION"))
        val mine = MyAnswer(body, (current.myAnswer?.version ?: 0) + 1, "t")
        val reveal = current.partnerAnswered || partnerAnswersOnSubmit
        val updated = current.copy(myAnswer = mine, revealed = reveal, partnerAnswered = reveal || current.partnerAnswered,
            partnerAnswer = if (reveal) PartnerAnswer("partner", "t") else null)
        days[i] = updated
        receipts[operationId] = body to updated
        return updated
    }

    override suspend fun history(cursor: String?, limit: Int): QuestionPage {
        calls += "history:${cursor ?: "-"}"
        maybeFail("history")
        val sorted = days.sortedByDescending { it.localDateIso }.filter { cursor == null || it.localDateIso < cursor }
        val page = sorted.take(limit)
        return QuestionPage(page, if (sorted.size > limit) page.last().localDateIso else null)
    }
}

private class MemQuestionCache : QuestionCache {
    val rows = mutableMapOf<Triple<String, String, String>, DailyQuestion>()
    override fun questionDays(userId: String, coupleId: String) =
        rows.filterKeys { it.first == userId && it.second == coupleId }.values.sortedByDescending { it.localDateIso }
    override fun replaceQuestionDays(userId: String, coupleId: String, days: List<DailyQuestion>) {
        rows.keys.removeAll { it.first == userId && it.second == coupleId }
        upsertQuestionDays(userId, coupleId, days)
    }
    override fun upsertQuestionDays(userId: String, coupleId: String, days: List<DailyQuestion>) {
        days.forEach { rows[Triple(userId, coupleId, it.id)] = it }
    }
    override fun purgeQuestionsOutside(userId: String, coupleId: String) {
        rows.keys.removeAll { it.first != userId || it.second != coupleId }
    }
    override fun purgeAllQuestions() = rows.clear()
}

class QuestionControllerTest {
    private val repo = FakeQuestionRepo()
    private val cache = MemQuestionCache()
    private val clock = QClock(Instant.parse("2026-12-10T03:00:00Z"))

    private fun TestScope.controller(locale: String = "vi") =
        QuestionController(repo, cache, TestScope(StandardTestDispatcher(testScheduler)), locale, clock)

    @Test
    fun bindLoadsTodayAndHistoryAndCachesThem() = runTest {
        val c = controller()
        c.bind(U, C)
        assertTrue(c.state.value.loading)
        advanceUntilIdle()
        val s = c.state.value
        assertEquals("q3", s.today?.id)
        assertEquals(listOf("q2", "q1"), s.history.map { it.id })
        assertEquals("Câu q3", s.prompt(s.today!!))
        assertFalse(s.loading)
        assertEquals(3, cache.questionDays(U, C).size)
    }

    @Test
    fun englishLocaleUsesFrozenEnglishPrompt() = runTest {
        val c = controller("en")
        c.bind(U, C); advanceUntilIdle()
        assertEquals("Question q3", c.state.value.prompt(c.state.value.today!!))
    }

    @Test
    fun cachedDaysShowWhileOfflineAndMarkStale() = runTest {
        cache.upsertQuestionDays(U, C, listOf(day("q3", "2026-12-10")))
        repo.failures += "today" to AppError(ErrorCode.NETWORK)
        val c = controller()
        c.bind(U, C)
        assertEquals("q3", c.state.value.today?.id)
        advanceUntilIdle()
        assertTrue(c.state.value.stale)
        assertNull(c.state.value.error)
        assertEquals("q3", c.state.value.today?.id)
    }

    @Test
    fun scopeChangePurgesOtherCouplesAndSignOutPurgesAll() = runTest {
        cache.upsertQuestionDays("other", "couple-x", listOf(day("x", "2026-12-01")))
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        assertTrue(cache.questionDays("other", "couple-x").isEmpty())
        c.bind(U, null)
        assertTrue(c.state.value.days.isEmpty())
        assertTrue(cache.rows.isEmpty())
        c.bind(U, C); advanceUntilIdle()
        c.bind(null, null)
        assertTrue(cache.rows.isEmpty())
        assertTrue(c.state.value.days.isEmpty())
    }

    @Test
    fun submitSavesAnswerAndEditUsesExpectedVersion() = runTest {
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        assertTrue(c.submit("q3", "  first  "))
        advanceUntilIdle()
        assertEquals(MyAnswer("first", 1, "t"), c.state.value.today?.myAnswer)
        assertEquals(QuestionStatus.WaitingPartner, c.state.value.today?.status)
        assertTrue(c.submit("q3", "second"))
        advanceUntilIdle()
        assertEquals(2, c.state.value.today?.myAnswer?.version)
        assertEquals("second", cache.questionDays(U, C).first().myAnswer?.body)
    }

    @Test
    fun invalidAnswerIsRejectedLocally() = runTest {
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        assertFalse(c.submit("q3", "   "))
        assertFalse(c.submit("q3", "x".repeat(2001)))
        assertEquals(AppError(ErrorCode.INVALID_INPUT, "ANSWER_LENGTH"), c.state.value.error)
        assertTrue(repo.calls.none { it.startsWith("submit") })
    }

    @Test
    fun networkRetryReusesOperationIdOnlyForSameBody() = runTest {
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        repo.failures += "submit" to AppError(ErrorCode.NETWORK)
        c.submit("q3", "hello"); advanceUntilIdle()
        c.submit("q3", "hello"); advanceUntilIdle()
        val ops = repo.calls.filter { it.startsWith("submit") }
        assertEquals(2, ops.size)
        assertEquals(ops[0], ops[1])
        assertEquals(1, c.state.value.today?.myAnswer?.version)

        repo.failures += "submit" to AppError(ErrorCode.NETWORK)
        c.submit("q3", "edit one"); advanceUntilIdle()
        c.submit("q3", "edit two"); advanceUntilIdle()
        val later = repo.calls.filter { it.startsWith("submit") }.drop(2)
        assertTrue(later[0] != later[1])
        assertEquals("edit two", c.state.value.today?.myAnswer?.body)
    }

    @Test
    fun secondAnswerRevealsBoth() = runTest {
        repo.days[0] = day("q3", "2026-12-10", partner = true)
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        assertEquals(QuestionStatus.PartnerAnswered, c.state.value.today?.status)
        assertNull(c.state.value.today?.partnerAnswer)
        c.submit("q3", "mine"); advanceUntilIdle()
        val t = c.state.value.today!!
        assertEquals(QuestionStatus.Revealed, t.status)
        assertEquals("partner", t.partnerAnswer?.body)
        assertFalse(c.submit("q3", "too late"))
        assertEquals(ErrorCode.QUESTION_LOCKED, c.state.value.error?.code)
    }

    @Test
    fun lockedByPartnerMeanwhileRefreshesInsteadOfRetrying() = runTest {
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        c.submit("q3", "first"); advanceUntilIdle()
        // Partner answers on their device: the pair is revealed and locked server-side.
        repo.days[0] = repo.days[0].copy(revealed = true, partnerAnswered = true, partnerAnswer = PartnerAnswer("partner", "t"))
        c.submit("q3", "edit"); advanceUntilIdle()
        assertEquals(ErrorCode.QUESTION_LOCKED, c.state.value.error?.code)
        assertEquals(QuestionStatus.Revealed, c.state.value.today?.status)
        assertEquals(1, repo.calls.count { it.startsWith("submit") } - 1)
    }

    @Test
    fun versionConflictFromOtherDeviceReloads() = runTest {
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        repo.days[0] = repo.days[0].copy(myAnswer = MyAnswer("from phone 2", 1, "t"))
        c.submit("q3", "from here"); advanceUntilIdle()
        assertEquals(AppError(ErrorCode.CONFLICT, "VERSION"), c.state.value.error)
        assertEquals("from phone 2", c.state.value.today?.myAnswer?.body)
    }

    @Test
    fun missedDayCanBeAnsweredFromHistory() = runTest {
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        c.submit("q1", "late answer"); advanceUntilIdle()
        assertEquals("late answer", c.state.value.day("q1")?.myAnswer?.body)
        assertEquals("q3", c.state.value.today?.id)
    }

    @Test
    fun historyPagesWithCursor() = runTest {
        repo.days.clear()
        fun dd(n: Int) = n.toString().padStart(2, '0')
        repeat(35) { i -> repo.days += day("d$i", if (i < 30) "2026-11-${dd(i + 1)}" else "2026-10-${dd(i - 29)}") }
        repo.todayIso = "2026-11-30"
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        assertEquals(30, c.state.value.days.size)
        assertTrue(c.state.value.canLoadMore)
        c.loadMore(); advanceUntilIdle()
        assertEquals(35, c.state.value.days.size)
        assertFalse(c.state.value.canLoadMore)
        assertEquals("history:2026-11-01", repo.calls.last())
    }

    @Test
    fun foregroundRebindRefreshesAtMostEvery30Seconds() = runTest {
        val c = controller()
        c.bind(U, C); advanceUntilIdle()
        c.bind(U, C); advanceUntilIdle()
        assertEquals(1, repo.calls.count { it == "today" })
        clock.now += 31.seconds
        repo.todayIso = "2026-12-10"
        c.bind(U, C); advanceUntilIdle()
        assertEquals(2, repo.calls.count { it == "today" })
    }

    @Test
    fun refreshRequestedWhileRefreshingRunsOnceMoreAfterwards() = runTest {
        val c = controller()
        c.bind(U, C)          // starts the first refresh
        c.refresh()           // signal arrives while it is in flight
        c.refresh()
        advanceUntilIdle()
        assertEquals(2, repo.calls.count { it == "today" })
    }
}
