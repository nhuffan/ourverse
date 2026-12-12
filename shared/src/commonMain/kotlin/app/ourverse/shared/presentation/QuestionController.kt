package app.ourverse.shared.presentation

import app.ourverse.shared.core.AppError
import app.ourverse.shared.core.ErrorCode
import app.ourverse.shared.core.OurverseException
import app.ourverse.shared.data.local.QuestionCache
import app.ourverse.shared.domain.question.DailyQuestion
import app.ourverse.shared.domain.question.QuestionRepository
import app.ourverse.shared.domain.question.QuestionRules
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlin.time.Clock
import kotlin.uuid.Uuid

data class QuestionUiState(
    /** Every assigned couple-day we know of (today + history), newest first. */
    val days: List<DailyQuestion> = emptyList(),
    /** Couple-local today as the server computed it; empty until the first successful fetch. */
    val todayIso: String = "",
    /** "vi" or "en": which frozen prompt text to show. */
    val locale: String = "vi",
    val loading: Boolean = false,
    val refreshing: Boolean = false,
    val loadingMore: Boolean = false,
    val canLoadMore: Boolean = false,
    /** Showing cached days because the last refresh failed transiently. */
    val stale: Boolean = false,
    /** Question ids with an answer submission in flight. */
    val submitting: Set<String> = emptySet(),
    val error: AppError? = null,
) {
    /** Today's question, or the newest cached one while offline before the first fetch. */
    val today: DailyQuestion? get() = days.firstOrNull { it.localDateIso == todayIso } ?: days.firstOrNull().takeIf { todayIso.isEmpty() }

    /** Earlier days (including missed ones that can still be answered). */
    val history: List<DailyQuestion> get() = days.filter { it.id != today?.id }

    fun day(id: String): DailyQuestion? = days.firstOrNull { it.id == id }
    fun prompt(question: DailyQuestion): String = question.prompt(locale)
    fun isSubmitting(id: String): Boolean = id in submitting

    companion object {
        val Initial = QuestionUiState()
    }
}

/**
 * Shared daily-question state (Q-01/02/03). The server assigns and freezes the day's question, hides the
 * partner's answer until both answered, and locks the pair at reveal. The client only caches the sanitized
 * shapes it was given and keeps one operation id per (question, body) so a retried submit is idempotent.
 */
class QuestionController(
    private val repository: QuestionRepository,
    private val cache: QuestionCache,
    private val scope: CoroutineScope,
    locale: String,
    private val clock: Clock = Clock.System,
) {
    private val _state = MutableStateFlow(QuestionUiState(locale = locale))
    val state: StateFlow<QuestionUiState> = _state.asStateFlow()

    private var userId: String? = null
    private var coupleId: String? = null
    private var nextCursor: String? = null
    private var lastRefreshAt = Long.MIN_VALUE / 2
    private var refreshAgain = false
    private val jobs = mutableListOf<Job>()
    /** questionId → (body, operation id) of the last submit that did not complete. */
    private val pendingOps = mutableMapOf<String, Pair<String, String>>()

    fun watch(onChange: (QuestionUiState) -> Unit): Cancellable {
        val job = scope.launch { state.collect { onChange(it) } }
        return Cancellable { job.cancel() }
    }

    /** Same contract as [DiaryController.bind]: a scope change purges every cached day of the old scope. */
    fun bind(userId: String?, coupleId: String?) {
        if (userId == this.userId && coupleId == this.coupleId) {
            if (coupleId != null && now() - lastRefreshAt >= FOREGROUND_REFRESH_MS) refresh()
            return
        }
        jobs.forEach { it.cancel() }
        jobs.clear()
        pendingOps.clear()
        nextCursor = null
        refreshAgain = false
        lastRefreshAt = Long.MIN_VALUE / 2
        this.userId = userId
        this.coupleId = coupleId
        val locale = _state.value.locale

        if (userId == null) {
            cache.purgeAllQuestions()
            _state.value = QuestionUiState(locale = locale)
            return
        }
        cache.purgeQuestionsOutside(userId, coupleId ?: "")
        if (coupleId == null) {
            _state.value = QuestionUiState(locale = locale)
            return
        }
        val cached = cache.questionDays(userId, coupleId)
        _state.value = QuestionUiState(days = cached, locale = locale, loading = cached.isEmpty())
        refresh()
    }

    fun refresh() = refresh(keepError = null)

    /** [keepError] stays visible after a successful reload (the conflict that triggered it). */
    private fun refresh(keepError: AppError?) {
        val (user, couple) = scopeOrNull() ?: return
        if (_state.value.refreshing) {
            // Signal/timer during an in-flight refresh: run once more afterwards instead of dropping it.
            refreshAgain = true
            return
        }
        lastRefreshAt = now()
        _state.update { it.copy(refreshing = true, error = keepError) }
        launchJob {
            try {
                // today() first: it lazily assigns every missed day, so history below already contains them.
                val today = repository.today()
                val page = repository.history(null, QuestionRules.PAGE_SIZE)
                if (!inScope(user, couple)) return@launchJob
                val days = sorted(page.items.filterNot { it.id == today.question.id } + today.question)
                cache.replaceQuestionDays(user, couple, days)
                nextCursor = page.nextCursor
                _state.update {
                    it.copy(days = days, todayIso = today.todayIso, canLoadMore = page.nextCursor != null, stale = false, error = keepError)
                }
            } catch (e: OurverseException) {
                if (inScope(user, couple)) report(e.error)
            } finally {
                if (inScope(user, couple)) {
                    _state.update { it.copy(refreshing = false, loading = false) }
                    if (refreshAgain) {
                        refreshAgain = false
                        refresh()
                    }
                }
            }
        }
    }

    fun loadMore() {
        val (user, couple) = scopeOrNull() ?: return
        val current = _state.value
        val cursor = nextCursor
        if (cursor == null || current.loadingMore || current.refreshing) return
        _state.update { it.copy(loadingMore = true) }
        launchJob {
            try {
                val page = repository.history(cursor, QuestionRules.PAGE_SIZE)
                if (!inScope(user, couple)) return@launchJob
                cache.upsertQuestionDays(user, couple, page.items)
                nextCursor = page.nextCursor
                _state.update { s -> s.copy(days = merge(s.days, page.items), canLoadMore = page.nextCursor != null) }
            } catch (e: OurverseException) {
                if (inScope(user, couple)) report(e.error)
            } finally {
                if (inScope(user, couple)) _state.update { it.copy(loadingMore = false) }
            }
        }
    }

    /**
     * Saves (or edits, while the partner has not answered) my answer. Returns false without a network call
     * when the input is invalid locally or the day is already revealed.
     */
    fun submit(questionId: String, body: String): Boolean {
        val (user, couple) = scopeOrNull() ?: return false
        val day = _state.value.day(questionId) ?: return false
        if (day.revealed) {
            _state.update { it.copy(error = AppError(ErrorCode.QUESTION_LOCKED)) }
            return false
        }
        val text = body.trim()
        if (!QuestionRules.isValidAnswer(text)) {
            _state.update { it.copy(error = AppError(ErrorCode.INVALID_INPUT, "ANSWER_LENGTH")) }
            return false
        }
        if (questionId in _state.value.submitting) return false
        if (day.myAnswer?.body == text) return true

        val operationId = pendingOps[questionId]?.takeIf { it.first == text }?.second ?: Uuid.random().toString()
        pendingOps[questionId] = text to operationId
        val expected = day.myAnswer?.version
        _state.update { it.copy(submitting = it.submitting + questionId, error = null) }
        launchJob {
            try {
                val updated = repository.submit(questionId, text, expected, operationId)
                if (!inScope(user, couple)) return@launchJob
                pendingOps.remove(questionId)
                cache.upsertQuestionDays(user, couple, listOf(updated))
                _state.update { it.copy(days = merge(it.days, listOf(updated))) }
            } catch (e: OurverseException) {
                if (!inScope(user, couple)) return@launchJob
                when (e.error.code) {
                    // The partner answered in between (locked) or my other device edited first: show the
                    // server truth instead of retrying blindly; the typed text stays in the editor.
                    ErrorCode.QUESTION_LOCKED, ErrorCode.CONFLICT -> {
                        pendingOps.remove(questionId)
                        _state.update { it.copy(error = e.error) }
                        lastRefreshAt = Long.MIN_VALUE / 2
                        refresh(keepError = e.error)
                    }
                    else -> report(e.error)
                }
            } finally {
                if (inScope(user, couple)) _state.update { it.copy(submitting = it.submitting - questionId) }
            }
        }
        return true
    }

    fun dismissError() = _state.update { it.copy(error = null) }

    // ---- internals

    private fun report(error: AppError) {
        if (error.code == ErrorCode.UNAUTHENTICATED) return // AppController moves to SignedOut.
        val transient = error.code == ErrorCode.NETWORK
        _state.update {
            it.copy(
                stale = it.stale || transient,
                error = if (transient && it.days.isNotEmpty()) it.error else error,
            )
        }
    }

    private fun merge(current: List<DailyQuestion>, incoming: List<DailyQuestion>): List<DailyQuestion> =
        sorted(current.filterNot { c -> incoming.any { it.id == c.id } } + incoming)

    private fun sorted(days: List<DailyQuestion>) = days.sortedByDescending { it.localDateIso }

    private fun launchJob(block: suspend CoroutineScope.() -> Unit) {
        jobs.removeAll { !it.isActive }
        jobs += scope.launch(block = block)
    }

    private fun scopeOrNull(): Pair<String, String>? {
        val u = userId ?: return null
        val c = coupleId ?: return null
        return u to c
    }

    private fun inScope(user: String, couple: String) = userId == user && coupleId == couple

    private fun now(): Long = clock.now().toEpochMilliseconds()

    private companion object {
        const val FOREGROUND_REFRESH_MS = 30_000L
    }
}
