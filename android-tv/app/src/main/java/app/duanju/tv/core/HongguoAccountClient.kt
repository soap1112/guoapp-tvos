package app.duanju.tv.core

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

data class HongguoQrSession(
    val token: String,
    val qrcodeBase64: String,
    val expireSeconds: Int,
) {
    companion object {
        fun from(data: JsonObject): HongguoQrSession? {
            val token = data.string("token")
            val qr = data.string("qrcodeBase64")
            if (token.isEmpty() || qr.isEmpty()) return null
            return HongguoQrSession(token, qr, data.int("expireSeconds").takeIf { it > 0 } ?: 180)
        }
    }
}

data class HongguoQrPollResult(
    val status: Status,
    val account: HongguoAccount?,
) {
    enum class Status { PENDING, SCANNED, EXPIRED, CANCELLED, CONFIRMED }

    companion object {
        fun from(data: JsonObject): HongguoQrPollResult {
            val status =
                when (data.string("status")) {
                    "scanned" -> Status.SCANNED
                    "expired" -> Status.EXPIRED
                    "cancelled" -> Status.CANCELLED
                    "confirmed" -> Status.CONFIRMED
                    else -> Status.PENDING
                }
            val account = (data["account"] as? JsonObject)?.let(HongguoAccount::fromJson)
            return HongguoQrPollResult(status, account)
        }
    }
}

data class HongguoCloudHistoryItem(
    val bookId: String,
    val title: String,
    val cover: String,
    val vid: String,
    val episodeIndex: Int,
    val positionMs: Int,
    val durationMs: Int,
    val episodeCount: Int,
    val updatedAtMs: Long,
) {
    companion object {
        fun from(data: JsonObject): HongguoCloudHistoryItem? {
            val bookId = data.string("bookId")
            if (bookId.isEmpty()) return null
            return HongguoCloudHistoryItem(
                bookId = bookId,
                title = data.string("title"),
                cover = data.string("cover"),
                vid = data.string("vid"),
                episodeIndex = data.int("episodeIndex").coerceAtLeast(1),
                positionMs = data.int("positionMs").coerceAtLeast(0),
                durationMs = data.int("durationMs").coerceAtLeast(0),
                episodeCount = data.int("episodeCount").coerceAtLeast(0),
                updatedAtMs = data.long("updatedAtMs"),
            )
        }
    }
}

data class ProgressReportRequest(
    val bookId: String,
    val vid: String,
    val episodeIndex: Int,
    val positionMs: Int,
    val durationMs: Int,
    val episodeCount: Int,
)

/** Account protocol adapter over the native core JSON request channel. */
class HongguoAccountClient(
    private val core: CoreClient = CoreClient,
) {
    suspend fun hongguoQrStart(): HongguoQrSession {
        val data = core.call(mapOf("action" to "hongguoQrStart"))
        return HongguoQrSession.from(data) ?: error("获取二维码失败，请重试")
    }

    suspend fun hongguoQrPoll(token: String): HongguoQrPollResult =
        HongguoQrPollResult.from(core.call(mapOf("action" to "hongguoQrPoll", "token" to token)))

    suspend fun setAccount(account: HongguoAccount?) {
        core.call((account?.toAuthPayload()?.toMutableMap() ?: mutableMapOf()).apply { put("action", "hongguoSetAccount") })
    }

    suspend fun hongguoCloudHistory(account: HongguoAccount): List<HongguoCloudHistoryItem> {
        val data = core.call(accountPayload(account).apply { put("action", "hongguoCloudHistory") })
        return data.objects("items").mapNotNull(HongguoCloudHistoryItem::from)
    }

    suspend fun hongguoReportProgress(
        account: HongguoAccount,
        request: ProgressReportRequest,
    ) {
        core.call(
            accountPayload(account).apply {
                put("action", "hongguoReportProgress")
                put("bookId", request.bookId)
                put("vid", request.vid)
                put("episodeIndex", request.episodeIndex)
                put("positionMs", request.positionMs)
                put("durationMs", request.durationMs)
                put("episodeCount", request.episodeCount)
            },
        )
    }

    private fun accountPayload(account: HongguoAccount): MutableMap<String, Any?> = account.toAuthPayload().toMutableMap()
}

private fun JsonObject.long(key: String): Long = (this[key] as? JsonPrimitive)?.contentOrNull?.toLongOrNull() ?: 0L
