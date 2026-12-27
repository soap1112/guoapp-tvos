package app.duanju.tv.core

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

data class Episode(
    val id: String,
    val title: String,
    val number: Int,
    val vip: Boolean,
    val raw: JsonObject,
) {
    fun requestJson(): JsonObject = raw

    companion object {
        fun fromJson(
            json: JsonObject,
            fallback: Int,
        ): Episode {
            val number = json.int("currentEpisode").takeIf { it > 0 } ?: fallback
            val raw =
                buildJsonObject {
                    json.forEach { (key, value) -> put(key, value) }
                    if (json.int("currentEpisode") <= 0) put("currentEpisode", number)
                }
            return Episode(
                id = json.string("id").ifEmpty { "ep-$number" },
                title = json.string("title").ifEmpty { "第${number}集" },
                number = number,
                vip = json.boolean("vip"),
                raw = raw,
            )
        }
    }
}

data class DramaDetail(
    val drama: SeriesItem,
    val episodes: List<Episode>,
    val warning: String,
) {
    companion object {
        fun fromJson(json: JsonObject): DramaDetail {
            val drama =
                (json["drama"] as? JsonObject)?.let(SeriesItem::fromJson)
                    ?: SeriesItem.fromJson(JsonObject(emptyMap()))
            val episodes = json.objects("chapters").mapIndexed { index, row -> Episode.fromJson(row, index + 1) }
            return DramaDetail(drama, episodes, json.string("warning"))
        }
    }
}

data class PlaybackPlan(
    val url: String,
    val headers: Map<String, String>,
    val quality: Int,
    val qualities: List<Int>,
    val session: String,
    val danmakuId: String,
    val routeIndex: Int,
    val routeCount: Int,
    val local: Boolean,
    val expiresAt: Int,
    val decryptionKey: String,
) {
    val hasAlternative: Boolean get() = session.isNotEmpty() && routeIndex + 1 < routeCount

    companion object {
        fun fromJson(json: JsonObject) =
            PlaybackPlan(
                url = json.string("url"),
                headers =
                    (json["headers"] as? JsonObject)?.mapValues { (_, value) -> (value as? JsonPrimitive)?.contentOrNull ?: "" }
                        ?: emptyMap(),
                quality = json.int("quality"),
                qualities =
                    (json["qualities"] as? JsonArray)?.let { values ->
                        values
                            .mapNotNull { value ->
                                (value as? JsonPrimitive)?.contentOrNull?.toIntOrNull()
                            }.distinct()
                            .sortedDescending()
                    }
                        ?: emptyList(),
                session = json.string("session"),
                danmakuId = json.string("danmakuId"),
                routeIndex = json.int("routeIndex"),
                routeCount = json.int("routeCount").takeIf { it > 0 } ?: 1,
                local = json.boolean("local"),
                expiresAt = json.int("expiresAt"),
                decryptionKey = json.string("decryptionKey"),
            )
    }
}

data class DanmakuItem(
    val id: String,
    val text: String,
    val timeMs: Int,
)

data class DanmakuPage(
    val episodeId: String,
    val startMs: Int,
    val nextMs: Int,
    val items: List<DanmakuItem>,
) {
    companion object {
        fun fromJson(json: JsonObject) =
            DanmakuPage(
                json.string("episodeId"),
                json.int("startMs"),
                json.int("nextMs"),
                json.objects("items").take(90).map { DanmakuItem(it.string("id"), it.string("text"), it.int("timeMs")) },
            )
    }
}

data class PlaybackProgress(
    val position: Double,
    val duration: Double,
)
