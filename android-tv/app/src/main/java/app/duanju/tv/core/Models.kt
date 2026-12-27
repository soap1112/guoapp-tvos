package app.duanju.tv.core

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

data class SeriesItem(
    val id: String,
    val bookId: String,
    val title: String,
    val cover: String,
    val source: String,
    val heat: String,
    val playCount: String,
    val score: String,
    val episodeCount: Int,
    val intro: String,
    val category: String = "",
    val onlineDate: String = "",
    val producer: String = "",
    val tags: List<String> = emptyList(),
    val releaseStatus: String = "",
) {
    companion object {
        fun fromJson(json: JsonObject) =
            SeriesItem(
                id = json.string("id"),
                bookId = json.string("sourceId").ifEmpty { json.string("bookId") },
                title = json.string("title"),
                cover = json.string("cover"),
                source = json.string("source"),
                heat = json.string("heat"),
                playCount = json.string("views").ifEmpty { json.string("playCount") },
                score = json.string("score"),
                episodeCount = json.int("episodes").takeIf { it != 0 } ?: json.int("episodeCount"),
                intro = json.string("description").ifEmpty { json.string("intro") },
                category = json.string("category"),
                onlineDate = json.string("onlineDate"),
                producer = json.string("producer"),
                tags = json["tags"]?.jsonArray?.map { it.jsonPrimitive.contentOrNull ?: "" } ?: emptyList(),
                releaseStatus = json.string("releaseStatus"),
            )
    }
}

data class RecommendationPage(
    val items: List<SeriesItem>,
    val nextCursor: String?,
    val hasMore: Boolean,
)

data class HongguoAccount(
    val userId: String = "",
    val nickname: String = "",
    val avatarUrl: String = "",
    val cookie: String = "",
    val ttToken: String = "",
    val deviceId: String = "",
    val installId: String = "",
    val deviceCookie: String = "",
) {
    val xTtToken: String get() = ttToken

    fun toAuthPayload(): Map<String, Any?> =
        mapOf(
            "cookie" to cookie,
            "ttToken" to ttToken,
            "deviceId" to deviceId,
            "installId" to installId,
            "deviceCookie" to deviceCookie,
        )

    companion object {
        fun fromJson(json: JsonObject) =
            HongguoAccount(
                userId = json.string("userId"),
                nickname = json.string("nickname"),
                avatarUrl = json.string("avatarUrl"),
                cookie = json.string("cookie"),
                ttToken = json.string("ttToken").ifEmpty { json.string("xTtToken") },
                deviceId = json.string("deviceId"),
                installId = json.string("installId"),
                deviceCookie = json.string("deviceCookie"),
            )
    }
}

data class WatchRecord(
    val series: SeriesItem,
    val episode: Int,
    val episodeTitle: String,
    val position: Double,
    val duration: Double,
    val updatedAt: Long,
) {
    val episodeKey: String get() = "${series.id}#$episode"
}

internal fun JsonObject.string(key: String): String = this[key]?.jsonPrimitive?.contentOrNull ?: ""

internal fun JsonObject.int(key: String): Int = this[key]?.jsonPrimitive?.contentOrNull?.toIntOrNull() ?: 0

internal fun JsonObject.boolean(key: String): Boolean = this[key]?.jsonPrimitive?.contentOrNull?.toBooleanStrictOrNull() ?: false

internal fun JsonObject.objects(key: String): List<JsonObject> = this[key]?.jsonArray?.map { it.jsonObject } ?: emptyList()
