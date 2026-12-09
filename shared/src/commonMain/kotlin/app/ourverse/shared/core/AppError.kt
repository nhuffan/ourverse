package app.ourverse.shared.core

/** Typed error codes from spec §6. Server raises them as SQLSTATE P0001 with the code as message. */
enum class ErrorCode {
    UNAUTHENTICATED,
    FORBIDDEN,
    INVALID_INPUT,
    INVITE_EXPIRED,
    INVITE_INVALID,
    COUPLE_FULL,
    ALREADY_PAIRED,
    CONFLICT,
    QUESTION_LOCKED,
    RATE_LIMITED,
    NETWORK,
    UNKNOWN,
    ;

    /** Only transient failures may be retried automatically (spec §8). */
    val isRetriable: Boolean get() = this == NETWORK || this == UNKNOWN

    companion object {
        fun fromServer(code: String?): ErrorCode =
            entries.firstOrNull { it.name == code?.trim() } ?: UNKNOWN
    }
}

/**
 * [detail] carries a sub-reason such as `PROFILE_REQUIRED`, `FUTURE_DATE`, `OTP_INVALID`.
 * Never put user content (emails, names, answers) in it — it may be logged.
 */
data class AppError(val code: ErrorCode, val detail: String? = null)

class OurverseException(val error: AppError, cause: Throwable? = null) :
    Exception("${error.code}${error.detail?.let { " ($it)" } ?: ""}", cause)
