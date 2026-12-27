package app.duanju.tv.core

import app.duanju.tv.core.logic.CoreRoute
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import java.util.concurrent.atomic.AtomicLong

sealed class CoreError(
    message: String,
) : Exception(message) {
    class Message(
        msg: String,
    ) : CoreError(msg)

    class Coded(
        val code: String,
        msg: String,
    ) : CoreError(msg)

    class Transport(
        msg: String,
    ) : CoreError(msg)
}

@OptIn(ExperimentalCoroutinesApi::class)
object CoreClient {
    val playbackDispatcher = Dispatchers.IO.limitedParallelism(1)
    val readDispatcher = Dispatchers.IO.limitedParallelism(4)
    private val json = Json
    private val playbackSequence = AtomicLong()
    private val sequenceLock = Any()
    private val readSequences = mutableMapOf<String, Long>()

    fun nextPlaybackSequence(): Long = playbackSequence.incrementAndGet()

    suspend fun call(
        payload: Map<String, Any?>,
        session: String? = null,
    ): JsonObject {
        val action = payload["action"] as? String ?: ""
        val request = encodeRequest(payload, session)
        try {
            return parseResponse(executeRequest(action, request))
        } catch (error: CancellationException) {
            throw error
        } catch (error: CoreError) {
            throw error
        } catch (error: Exception) {
            throw CoreError.Transport(error.message ?: "本地核心调用失败")
        }
    }

    private fun encodeRequest(
        payload: Map<String, Any?>,
        session: String?,
    ): String =
        buildJsonObject {
            payload.forEach { (key, value) -> if (value != null) put(key, value.toJsonElement()) }
            if (session != null) {
                put("session", session)
                put("sequence", nextSequence(session))
            }
        }.toString()

    private fun nextSequence(session: String): Long =
        synchronized(sequenceLock) {
            val next = (readSequences[session] ?: 0L) + 1L
            readSequences[session] = next
            next
        }

    private suspend fun executeRequest(
        action: String,
        request: String,
    ): String =
        withContext(if (CoreRoute.lane(action) == app.duanju.tv.core.logic.CoreLane.PLAYBACK) playbackDispatcher else readDispatcher) {
            DuanjuBridge.request(request)
        }

    private fun parseResponse(response: String): JsonObject {
        val envelope = json.parseToJsonElement(response) as? JsonObject ?: JsonObject(emptyMap())
        val ok = (envelope["ok"] as? JsonPrimitive)?.contentOrNull?.toBooleanStrictOrNull() == true
        if (!ok) {
            val message = (envelope["error"] as? JsonPrimitive)?.contentOrNull ?: "读取失败，请重试"
            if (CoreRoute.isCancellation(message)) throw CancellationException(message)
            val code = (envelope["code"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            if (code.isNotEmpty()) throw CoreError.Coded(code, message)
            throw CoreError.Message(message)
        }
        return envelope["data"] as? JsonObject ?: JsonObject(emptyMap())
    }

    suspend fun ensureInitialized(dataDir: String) {
        call(mapOf("action" to "initialize", "directory" to dataDir))
    }

    suspend fun fetchRecommendations(
        pool: String,
        cursor: String? = null,
        refresh: Boolean = false,
    ): RecommendationPage {
        val data =
            call(
                mapOf(
                    "action" to "recommendations",
                    "category" to pool,
                    "command" to if (cursor == null) "" else "more",
                    "force" to refresh,
                ),
            )
        val items = data.objects("items").map(SeriesItem::fromJson)
        val hasMore = data.boolean("hasMore")
        val page = data.int("page")
        return RecommendationPage(items, if (hasMore) page.toString() else null, hasMore)
    }
}

private fun Any.toJsonElement(): JsonElement =
    when (this) {
        is JsonElement -> {
            this
        }

        is String -> {
            kotlinx.serialization.json.JsonPrimitive(this)
        }

        is Boolean -> {
            kotlinx.serialization.json.JsonPrimitive(this)
        }

        is Int -> {
            kotlinx.serialization.json.JsonPrimitive(this)
        }

        is Long -> {
            kotlinx.serialization.json.JsonPrimitive(this)
        }

        is Double -> {
            kotlinx.serialization.json.JsonPrimitive(this)
        }

        is Float -> {
            kotlinx.serialization.json.JsonPrimitive(this)
        }

        is Map<*, *> -> {
            buildJsonObject {
                this@toJsonElement.forEach { (key, value) ->
                    if (key is String &&
                        value != null
                    ) {
                        put(key, value.toJsonElement())
                    }
                }
            }
        }

        is Iterable<*> -> {
            kotlinx.serialization.json.buildJsonArray { this@toJsonElement.forEach { if (it != null) add(it.toJsonElement()) } }
        }

        else -> {
            kotlinx.serialization.json.JsonPrimitive(toString())
        }
    }
