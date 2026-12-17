package app.ourverse.shared.presentation

import app.ourverse.shared.data.local.LocalDatabase
import app.ourverse.shared.data.local.SqlCache
import app.ourverse.shared.data.remote.SupabaseAccountRepository
import app.ourverse.shared.data.remote.SupabaseConfig
import app.ourverse.shared.data.remote.SupabaseDiaryRepository
import app.ourverse.shared.data.remote.SupabaseQuestionRepository
import app.ourverse.shared.data.remote.createOurverseSupabase
import app.ourverse.shared.data.sync.SupabaseChangeSignals
import app.ourverse.shared.platform.DraftPhotoStore
import app.ourverse.shared.platform.SecureStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch

/**
 * Composition root shared by both apps (constructor injection, no DI framework). Binds the diary scope to
 * the root state: SignedOut purges all local private content; any non-Ready state purges couple content.
 */
class Ourverse internal constructor(
    val app: AppController,
    val diary: DiaryController,
    val questions: QuestionController,
    private val sync: SyncCoordinator,
    scope: CoroutineScope,
) {
    /** Platform lifecycle: true while the app is visible (realtime signals + periodic refresh run only then). */
    fun setForeground(active: Boolean) = sync.setForeground(active)

    init {
        scope.launch {
            app.state.collect { s ->
                sync.setCouple(
                    s.couple?.id?.takeIf {
                        s.root == RootState.Ready || s.root == RootState.WaitingPartner || s.root == RootState.NeedsRelationshipSetup
                    },
                )
                when (s.root) {
                    RootState.Loading -> Unit
                    RootState.SignedOut -> {
                        diary.bind(null, null, null)
                        questions.bind(null, null)
                    }
                    RootState.Ready -> {
                        diary.bind(s.profile?.id, s.couple?.id, s.couple?.timeZone)
                        questions.bind(s.profile?.id, s.couple?.id)
                    }
                    else -> {
                        diary.bind(s.profile?.id ?: "", null, null)
                        questions.bind(s.profile?.id ?: "", null)
                    }
                }
            }
        }
    }

    companion object {
        fun create(
            config: SupabaseConfig,
            secureStore: SecureStore,
            deviceLocale: String,
            database: LocalDatabase,
            photos: DraftPhotoStore,
        ): Ourverse = create(config, secureStore, deviceLocale, database, photos, MainScope())

        /** Android passes `viewModelScope`. */
        fun create(
            config: SupabaseConfig,
            secureStore: SecureStore,
            deviceLocale: String,
            database: LocalDatabase,
            photos: DraftPhotoStore,
            scope: CoroutineScope,
        ): Ourverse {
            val client = createOurverseSupabase(config, secureStore)
            val cache = SqlCache(database)
            val app = AppController(
                repository = SupabaseAccountRepository(client, config.url),
                scope = scope,
                deviceLocale = { deviceLocale },
                bootstrapCache = cache,
            )
            val diary = DiaryController(SupabaseDiaryRepository(client, config.url), cache, photos, scope)
            val locale = if (deviceLocale.startsWith("en")) "en" else "vi"
            val questions = QuestionController(SupabaseQuestionRepository(client), cache, scope, locale)
            val sync = SyncCoordinator(
                signals = SupabaseChangeSignals(client),
                scope = scope,
                refreshApp = app::refresh,
                refreshDiary = diary::refresh,
                refreshQuestions = questions::refresh,
            )
            return Ourverse(app, diary, questions, sync, scope)
        }
    }
}
