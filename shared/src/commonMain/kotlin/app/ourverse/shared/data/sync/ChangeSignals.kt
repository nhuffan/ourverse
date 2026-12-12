package app.ourverse.shared.data.sync

import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.realtime.RealtimeChannel
import io.github.jan.supabase.realtime.broadcastFlow
import io.github.jan.supabase.realtime.channel
import io.github.jan.supabase.realtime.realtime
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.GlobalScope
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive

/** What changed on the server for this couple. Signals carry no content; clients refetch through RPCs. */
enum class ChangeKind {
    Diary,
    Questions,
    Couple,
    /** The channel (re)subscribed: anything may have changed while disconnected. */
    Connected,
}

/** Spec §8: realtime is invalidation only, never durable delivery. */
fun interface ChangeSignals {
    /** Cold flow: collecting subscribes to `couple:<id>`, cancelling unsubscribes. */
    fun changes(coupleId: String): Flow<ChangeKind>
}

/** Private broadcast channel `couple:<id>`; the server only lets live members of that couple join. */
class SupabaseChangeSignals(private val client: SupabaseClient) : ChangeSignals {
    override fun changes(coupleId: String): Flow<ChangeKind> = callbackFlow {
        val channel = client.channel("couple:$coupleId") { isPrivate = true }
        launch {
            channel.broadcastFlow<JsonObject>(event = "changed").collect { payload ->
                when (payload["kind"]?.jsonPrimitive?.contentOrNull) {
                    "diary" -> trySend(ChangeKind.Diary)
                    "questions" -> trySend(ChangeKind.Questions)
                    "couple" -> trySend(ChangeKind.Couple)
                }
            }
        }
        launch {
            channel.status.collect { if (it == RealtimeChannel.Status.SUBSCRIBED) trySend(ChangeKind.Connected) }
        }
        channel.subscribe()
        awaitClose {
            // awaitClose cannot suspend; leaving the channel must outlive the cancelled collector.
            @OptIn(DelicateCoroutinesApi::class)
            GlobalScope.launch { runCatching { client.realtime.removeChannel(channel) } }
        }
    }
}
